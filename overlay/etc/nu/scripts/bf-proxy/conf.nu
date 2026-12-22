use bf
use bots.nu
use tls.nu

# Schema
export const schema = "https://schemas.bfren.dev/docker/caddy-proxy/domains/2026-12.json"

# Valid ACME challenge types
export const challenges = ["http" "dns"]

# Valid retry durations (empty disables retries)
export const duration_pattern = '^(\d+(ms|s|m))?$'

# Valid host names (used for DNS challenge override domains)
export const host_pattern = '^([a-z0-9_]([a-z0-9_-]*[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?$'

# Valid request header names (used for userHeader)
export const header_pattern = '^[A-Za-z0-9_-]+$'

# Address of the health check server used by health.d/10-caddy.nu - bound to localhost so it is never exposed, and with no
# access log so health checks do not fill the container log
export const health_listen = "127.0.0.1:2020"

# Address of the admin API - a Unix socket, so nothing that can make network requests can reach it, even from
# inside the container (the directory is created and owned by www in init.d/13-caddy.nu)
export const admin_dir = "/run/caddy"
export const admin_address = $"unix/($admin_dir)/admin.sock"

# Valid load balancing selection policies
export const lb_policies = ["random" "round_robin" "least_conn" "first" "ip_hash" "uri_hash" "client_ip_hash"]

# Build the options record used to generate configuration, using the current environment
export def opts []: nothing -> record {
    {
        proxy_domain: (bf env --safe PROXY_DOMAIN)
        email: (bf env --safe PROXY_LETS_ENCRYPT_EMAIL)
        live: (bf env check PROXY_LETS_ENCRYPT_LIVE)
        internal_ca: (bf env check PROXY_USE_INTERNAL_CA)
        challenge: (bf env PROXY_ACME_CHALLENGE "http")
        retry: (bf env --safe PROXY_UPSTREAM_RETRY)
        dns_provider: (bf env PROXY_DNS_PROVIDER "hetzner" | str trim | str lowercase)
        dns_ttl: (bf env --safe PROXY_DNS_TTL)
        dns_propagation_delay: (bf env --safe PROXY_DNS_PROPAGATION_DELAY)
        dns_propagation_timeout: (bf env --safe PROXY_DNS_PROPAGATION_TIMEOUT)
        dns_resolvers: (bf env --safe PROXY_DNS_RESOLVERS | split row " " | where $it != "")
        dns_override_zone: (bf env --safe PROXY_DNS_OVERRIDE_ZONE | str trim | str lowercase)
        harden: (bf env check PROXY_HARDEN)
        redirect_to_primary: (bf env check PROXY_SSL_REDIRECT_TO_CANONICAL)
        block_ai_bots: (bf env check PROXY_BLOCK_AI_BOTS)
        ai_bots: (bots load (bf env --safe PROXY_AI_BOTS))
        access_log: (bf env check PROXY_ACCESS_LOG)
        public: (bf env --safe PROXY_PUBLIC)
        storage: (bf env --safe PROXY_STORAGE)
        users: (load_users (bf env --safe PROXY_USERS))
    }
}

# Read options from the environment and domains from conf.json, and check both for errors
export def read []: nothing -> record {
    let opts = opts
    let domains = load (bf env PROXY_CONF) $opts
    let errors = validate $domains $opts | append (check_env $domains $opts)
    {opts: $opts, domains: $domains, errors: $errors}
}

# Open and parse a JSON file, writing an error if it is not valid JSON
export def open_json [
    path: string    # Path to the JSON file
    script: string  # The name of the calling script (used in the error message)
]: nothing -> any {
    try {
        open --raw $path | from json
    } catch {
        bf write error $"($path) is not valid JSON." $script
    }
}

# Load the conf.json file and return the list of normalised domains
export def load [
    path: string    # Absolute path to conf.json
    opts: record    # Options record (see opts)
]: nothing -> list<record> {
    # without conf.json only the proxy domain will be served
    if ($path | bf fs is_not_file) {
        bf write warn $"($path) does not exist - see proxy-conf-sample.json." conf/load
        return []
    }

    open_json $path conf/load
        | get --optional domains
        | default []
        | each {|x| normalise $x $opts }
}

# Normalise a domain definition from conf.json, applying defaults from $opts
export def normalise [
    domain: record  # Domain definition from conf.json
    opts: record    # Options record (see opts)
]: nothing -> record {
    let d = $domain
    let primary = $d | get --optional primary | default "" | str trim | str lowercase
    let challenge = $d | get --optional challenge | default $opts.challenge
    {
        primary: $primary
        aliases: ($d
            | get --optional aliases
            | default []
            | each {|x| $x | str trim | str lowercase }
            | where $it != ""
        )
        upstream: ($d
            | get --optional upstream
            | as_list
        )
        lb: ($d
            | get --optional lb
            | default "random"
        )
        retry: ($d
            | get --optional retry
            | default $opts.retry
            | into string
        )
        challenge: $challenge
        # BF_PROXY_DNS_OVERRIDE_ZONE only applies to domains using the dns challenge - set to "" to disable it
        dns_override: ($d
            | get --optional dnsOverrideDomain
            | default (if $challenge == "dns" { delegated_name $primary $opts } else { "" })
            | str trim
            | str lowercase
        )
        redirect_to_primary: ($d
            | get --optional redirectToPrimary
            | default $opts.redirect_to_primary
        )
        auth: ($d
            | get --optional auth
            | default false
        )
        # not converted to a string, so validate_domain can reject anything else (e.g. true)
        user_header: ($d
            | get --optional userHeader
            | default ""
        )
        headers: ($d
            | get --optional headers
            | default {}
        )
        routes: ($d
            | get --optional routes
            | default []
        )
        clacks: ($d
            | get --optional clacks
            | default true
        )
        compress: ($d
            | get --optional compress
            | default true
        )
        tls_skip_verify: ($d
            | get --optional tlsSkipVerify
            | default false
        )
        custom: ($d
            | get --optional custom
            | default false
        )
    }
}

# Convert a value that may be missing, a string or a list into a list of non-empty strings
export def as_list []: any -> list<string> {
    [$in]
        | flatten
        | where {|x| $x != null }
        | each {|x| $x | into string | str trim }
        | where {|x| $x != "" }
}

# Return the name used for a host's DNS challenge records in BF_PROXY_DNS_OVERRIDE_ZONE,
# e.g. send.example.com.acme.example.net (empty if the zone is not set)
export def delegated_name [
    host: string    # Host name, e.g. send.example.com
    opts: record    # Options record (see opts)
]: nothing -> string {
    if $host == "" or $opts.dns_override_zone == "" { "" } else { $"($host).($opts.dns_override_zone)" }
}

# Return all host names (primary and aliases) for a normalised domain
export def hosts [domain: record]: nothing -> list<string> {
    [$domain.primary] | append $domain.aliases
}

# Return the messages of rules that have failed - each rule is a list of [failed: bool, message: string]
export def failures [
    --prefix: string    # Optional prefix for each message, e.g. the domain name
    rules: list         # Rules to check
]: nothing -> list<string> {
    $rules
        | where {|r| $r.0 }
        | each {|r| if ($prefix | is-empty) { $"($r.1)." } else { $"($prefix): ($r.1)." } }
}

# Validate a list of normalised domains, returning a list of error messages (empty if valid)
export def validate [
    domains: list<record>   # Normalised domains
    opts: record            # Options record (see opts)
]: nothing -> list<string> {
    let per_domain = $domains
        | enumerate
        | each {|x| validate_domain $x.item $x.index $opts }
        | flatten

    # host names must be unique across all domains (including the proxy domain)
    let duplicates = $domains
        | each {|d| hosts $d }
        | flatten
        | append $opts.proxy_domain
        | where $it != ""
        | uniq --repeated

    $per_domain | append (failures [
        [($duplicates | is-not-empty)   $"Host names must be unique - duplicates: ($duplicates | str join ', ')"]
    ])
}

# Validate a normalised domain, returning a list of error messages (empty if valid)
export def validate_domain [
    d: record       # Normalised domain
    index: int      # Position of the domain in conf.json (used in messages when primary is not set)
    opts: record    # Options record (see opts)
]: nothing -> list<string> {
    let name = if $d.primary == "" { $"domains[($index)]" } else { $d.primary }
    let wildcards = hosts $d | where ($it | str starts-with "*")
    let auth_type = $d.auth | describe
    let user_header_type = $d.user_header | describe
    let unknown_users = if ($auth_type | str starts-with "list") {
        $d.auth | where $it not-in ($opts.users | columns)
    } else {
        []
    }

    let domain_errors = failures --prefix $name [
        [
            ($d.primary == "")
            "primary must be set"
        ]
        [
            ($d.primary | str starts-with "*")
            "primary cannot be a wildcard"
        ]
        [
            ($d.challenge not-in $challenges)
            $"challenge must be one of ($challenges | str join ', ')"
        ]
        [
            ($d.lb not-in $lb_policies)
            $"lb must be one of ($lb_policies | str join ', ')"
        ]
        [
            (not ($d.retry =~ $duration_pattern))
            $"retry '($d.retry)' must be a duration, e.g. 5s, 500ms or 1m"
        ]
        # wildcard certificates can only be issued using the DNS challenge
        [
            (($wildcards | is-not-empty) and $d.challenge != "dns")
            $"wildcard aliases \(($wildcards | str join ', ')\) require the dns challenge"
        ]
        # the TXT record can be created in another zone (e.g. when _acme-challenge is a CNAME to a zone hosted by the DNS provider)
        [
            ($d.dns_override != "" and $d.challenge != "dns")
            "dnsOverrideDomain requires the dns challenge"
        ]
        [
            ($d.dns_override != "" and not ($d.dns_override =~ $host_pattern))
            $"dnsOverrideDomain '($d.dns_override)' must be a host name, e.g. acme.example.net"
        ]
        # there must be a default upstream unless the domain is custom (when the user controls everything)
        [
            (($d.upstream | is-empty) and (not $d.custom))
            "upstream must be set"
        ]
        # anything other than a list is treated as true (all users), so e.g. "fred" instead of ["fred"] would let
        # every user in
        [
            ($auth_type != "bool" and not ($auth_type | str starts-with "list"))
            "auth must be true, false or a list of user names"
        ]
        [
            ($unknown_users | is-not-empty)
            $"unknown auth users ($unknown_users | str join ', ')"
        ]
        [
            ($user_header_type != "string" or ($d.user_header != "" and not ($d.user_header =~ $header_pattern)))
            "userHeader must be a header name, e.g. X-Authentik-Username"
        ]
        # without auth nobody has logged in, so there is no user to pass on
        [
            ($d.user_header != "" and $d.auth == false)
            "userHeader requires auth"
        ]
    ]

    let upstream_errors = $d.upstream
        | each {|u| check_upstream $u $name }
        | flatten
    let route_errors = $d.routes
        | enumerate
        | each {|r| check_route $r.item $"($name) routes[($r.index)]" }
        | flatten

    [...$domain_errors ...$upstream_errors ...$route_errors]
}

# Validate an upstream URL, returning a list of error messages
export def check_upstream [
    upstream: string    # Upstream URL, e.g. http://app:5000
    name: string        # Name to use in error messages
]: nothing -> list<string> {
    let parsed = try {
        $upstream | url parse
    } catch {
        {scheme: "", host: "", path: ""}
    }

    if $parsed.scheme == "" or $parsed.host == "" {
        return (failures --prefix $name [[true $"upstream '($upstream)' is not a valid URL"]])
    }

    failures --prefix $name [
        [
            ($parsed.scheme not-in ["http" "https"])
            $"upstream '($upstream)' must use http or https"
        ]
        [
            ($parsed.path not-in ["" "/"])
            $"upstream '($upstream)' cannot include a path - use a route with stripPrefix instead"
        ]
    ]
}

# Validate an additional route definition, returning a list of error messages
export def check_route [
    route: record   # Route definition
    name: string    # Name to use in error messages
]: nothing -> list<string> {
    let actions = ["upstream" "redirect" "root"] | where {|k| ($route | get --optional $k) != null }
    if ($actions | length) != 1 {
        return (failures --prefix $name [[true "must have exactly one of upstream, redirect or root"]])
    }

    $route
        | get --optional upstream
        | as_list
        | each {|u| check_upstream $u $name }
        | flatten
}

# Check environment variables required to generate configuration, returning a list of error messages
export def check_env [
    domains: list<record>   # Normalised domains
    opts: record            # Options record (see opts)
]: nothing -> list<string> {
    let uses_dns = ($opts.challenge == "dns") or ($domains | any {|d| $d.challenge == "dns" })
    let token_var = token_var $opts
    let no_token = (bf env --safe $token_var) == ""
    # valid DNS providers for the dns challenge - each uses BF_PROXY_<PROVIDER>_TOKEN
    let dns_providers = $tls.dns_providers | columns

    failures [
        [($opts.proxy_domain == "")                             "BF_PROXY_DOMAIN must be set"]
        [($opts.email == "" and (not $opts.internal_ca))        "BF_PROXY_LETS_ENCRYPT_EMAIL must be set"]
        [($opts.challenge not-in $challenges)                   $"BF_PROXY_ACME_CHALLENGE must be one of ($challenges | str join ', ')"]
        [($opts.dns_provider not-in $dns_providers)             $"BF_PROXY_DNS_PROVIDER must be one of ($dns_providers | str join ', ')"]
        [($uses_dns and $no_token and (not $opts.internal_ca))  $"BF_($token_var) must be set to use the dns challenge with ($opts.dns_provider)"]
        [(not ($opts.dns_ttl =~ $duration_pattern))             $"BF_PROXY_DNS_TTL '($opts.dns_ttl)' must be a duration, e.g. 60s"]
        [($opts.dns_override_zone != "" and not ($opts.dns_override_zone =~ $host_pattern))  $"BF_PROXY_DNS_OVERRIDE_ZONE '($opts.dns_override_zone)' must be a domain name, e.g. acme.example.net"]
    ]
}

# Return the name of the variable holding the DNS provider token (without the BF_ prefix), e.g. PROXY_HETZNER_TOKEN
export def token_var [
    opts: record    # Options record (see opts)
]: nothing -> string {
    $"PROXY_($opts.dns_provider | str uppercase)_TOKEN"
}

# Load basic auth users from a JSON file of {username: bcrypt hash}
export def load_users [path: string]: nothing -> record {
    if $path == "" or ($path | bf fs is_not_file) { return {} }
    open_json $path conf/load_users
}
