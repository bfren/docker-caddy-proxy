use bots.nu
use conf.nu

# Response headers added to every proxied site (can be overridden per domain using 'headers' in conf.json, or set to
# null there so the proxy does not add them - e.g. Vaultwarden must control X-Frame-Options itself)
export const secure_headers = {
    "Strict-Transport-Security": "max-age=63072000"
    "X-Frame-Options": "SAMEORIGIN"
    "X-Content-Type-Options": "nosniff"
    "Referrer-Policy": "strict-origin-when-cross-origin"
}

# Header added to keep the name of Sir Terry Pratchett in the overhead - see http://www.gnuterrypratchett.com
export const clacks_header = {"X-Clacks-Overhead": "GNU Terry Pratchett"}

# File extensions served with long-lived cache headers from the proxy domain's public directory
export const static_extensions = ["css" "gif" "gz" "ico" "jpeg" "jpg" "js" "mp4" "ogg" "ogv" "otf" "png" "svg" "svgz" "ttf" "webm" "webp" "woff" "woff2"]

# Upstream status codes that cause the maintenance page to be shown
export const maintenance_codes = [502 503 504]

# Name of the maintenance page in the public directory
export const maintenance_page = "maintenance.html"

# Parse an upstream URL into a Caddy upstream dial address and whether or not it uses TLS
export def parse_upstream [upstream: string]: nothing -> record {
    let parsed = $upstream | url parse
    let tls = $parsed.scheme == "https"
    let port = if $parsed.port != "" { $parsed.port } else if $tls { "443" } else { "80" }
    {dial: $"($parsed.host):($port)", tls: $tls}
}

# Build a reverse_proxy handler for one or more upstream URLs
export def reverse_proxy [
    --retry: string = ""    # Keep retrying upstreams that cannot be reached for this long, e.g. 5s (empty or 0s to disable)
    --tls-skip-verify       # Do not verify the certificates of https upstreams (e.g. self-signed)
    upstreams: list<string> # Upstream URLs - must all use the same scheme
    lb: string              # Load balancing selection policy (only used with multiple upstreams)
    public: string          # Public directory containing the maintenance page
]: nothing -> record {
    let parsed = $upstreams | each {|u| parse_upstream $u }
    let handler = {
        handler: "reverse_proxy"
        upstreams: ($parsed | each {|p| {dial: $p.dial} })
        # always pass the original Host - Caddy changes it to the upstream address for https upstreams, which breaks
        # apps that check it (e.g. UniFi OS rejects WebSockets when Host does not match Origin)
        headers: {request: {set: {Host: ["{http.request.hostport}"], "X-Real-IP": ["{http.request.remote.host}"]}}}
        handle_response: [{
            match: {status_code: $maintenance_codes}
            routes: [{handle: (maintenance_handlers $public)}]
        }]
    }

    let with_tls = if ($parsed | any {|p| $p.tls }) {
        let tls = if $tls_skip_verify { {insecure_skip_verify: true} } else { {} }
        $handler | insert transport {protocol: "http", tls: $tls}
    } else { $handler }

    # choose between multiple upstreams, and retry upstreams that cannot be reached (e.g. while a container restarts)
    let load_balancing = {}
        | merge (if ($upstreams | length) > 1 { {selection_policy: {policy: $lb}} } else { {} })
        | merge (if (retries $retry) { {try_duration: $retry, try_interval: "250ms"} } else { {} })

    if ($load_balancing | is-empty) { $with_tls } else { $with_tls | insert load_balancing $load_balancing }
}

# Returns true if $retry is a non-zero duration
export def retries [retry: string]: nothing -> bool {
    $retry != "" and not ($retry =~ '^0+(ms|s|m)$')
}

# Handlers that serve the maintenance page with a 503 status
export def maintenance_handlers [public: string]: nothing -> list<record> {
    [
        {handler: "rewrite", uri: $"/($maintenance_page)"}
        {handler: "headers", response: {set: {"Cache-Control": ["no-store"]}}}
        {handler: "file_server", root: $public, status_code: 503}
    ]
}

# Build a headers handler from the secure headers (plus the clacks header if enabled) merged with custom headers -
# a custom header set to null is not added at all, so the upstream's own value (or none) is passed through
export def headers_handler [
    --clacks (-c)   # Add the X-Clacks-Overhead header
    custom: record  # Custom headers to add, override, or set to null to leave out
]: nothing -> record {
    let set = $secure_headers
        | merge (if $clacks { $clacks_header } else { {} })
        | merge $custom
        | record where value != null
        | record each {|key, value| {$key: [($value | into string)]} }
    {handler: "headers", response: {set: $set, deferred: true}}
}

# Build an encode handler that compresses responses using zstd or gzip (whichever the client prefers)
export def encode_handler []: nothing -> record {
    {handler: "encode", encodings: {zstd: {}, gzip: {}}, prefer: ["zstd" "gzip"]}
}

# Build a route that blocks AI bots by user agent
export def block_ai_bots_route [
    agents: list<string>    # User agents to block
]: nothing -> record {
    {
        match: [{header_regexp: {"User-Agent": {pattern: (bots pattern $agents)}}}]
        handle: [{handler: "static_response", status_code: 403}]
        terminal: true
    }
}

# Build a basic authentication handler
export def auth_handler [
    auth: any       # true (all users) or a list of user names
    users: record   # Record of {username: bcrypt hash}
]: nothing -> record {
    let names = if ($auth | describe | str starts-with "list") { $auth } else { $users | columns }
    let accounts = $names | each {|n| {username: $n, password: ($users | get $n)} }
    {
        handler: "authentication"
        providers: {
            http_basic: {
                accounts: $accounts
                hash: {algorithm: "bcrypt"}
                # browsers send the password with every request, and each bcrypt check takes about a second of CPU time -
                # so remember the results. Don't lower the bcrypt cost instead: it makes stolen hashes easier to crack.
                # The cache holds plaintext passwords in memory, and Caddy has no option to hash them - accepted, as
                # anyone who can read Caddy's memory can also see passwords arriving with each request.
                hash_cache: {}
                realm: "restricted"
            }
        }
    }
}

# Build a handler that tells the upstream who has logged in - only use it after auth_handler: without a user, Caddy sends
# the literal text {http.auth.user.id}, which an app that trusts the header would take as a user name
export def user_header_handler [
    name: string    # Request header name
]: nothing -> record {
    # set (not add), so a value sent by the browser is always replaced
    {handler: "headers", request: {set: {$name: ["{http.auth.user.id}"]}}}
}

# Build a route for an entry in a domain's 'routes' in conf.json
export def path_route [
    --retry: string = ""    # Keep retrying upstreams that cannot be reached for this long (see reverse_proxy)
    --tls-skip-verify       # Do not verify the certificates of https upstreams (see reverse_proxy)
    route: record           # Route definition from conf.json
    public: string          # Public directory containing the maintenance page
]: nothing -> record {
    let path = $route | get --optional path
    let match = if ($path | is-empty) { {} } else { {match: [{path: ($path | conf as_list)}]} }

    let strip = $route | get --optional stripPrefix
    let rewrite = if ($strip | is-empty) { [] } else { [{handler: "rewrite", strip_path_prefix: $strip}] }

    let action = if ($route | get --optional upstream) != null {
        reverse_proxy --retry $retry --tls-skip-verify=$tls_skip_verify ($route.upstream | conf as_list) ($route | get --optional lb | default "random") $public
    } else if ($route | get --optional redirect) != null {
        {
            handler: "static_response"
            status_code: ($route | get --optional status | default 301)
            headers: {Location: [$route.redirect]}
        }
    } else {
        {handler: "file_server", root: $route.root}
    }

    $match | merge {handle: [...$rewrite $action], terminal: true}
}

# Build the main route for a domain - all requests for the domain's hosts are handled by a single subroute
export def domain_route [
    --before-routes: list<record> = []  # Routes from *.before.json files in the domain's .d directory
    --extra-routes: list<record> = []   # Routes from other *.json files in the domain's .d directory
    domain: record                      # Normalised domain
    opts: record                        # Options record (see conf opts)
]: nothing -> record {
    let d = $domain

    # redirect aliases to the primary domain
    let redirect = if $d.redirect_to_primary and ($d.aliases | is-not-empty) {
        [{
            match: [{not: [{host: [$d.primary]}]}]
            handle: [{
                handler: "static_response"
                status_code: 301
                headers: {Location: [$"https://($d.primary){http.request.uri}"]}
            }]
            terminal: true
        }]
    } else { [] }

    # block AI bots
    let ai_bots = $opts | get --optional ai_bots | default []
    let bots = if $opts.block_ai_bots and ($ai_bots | is-not-empty) { [(block_ai_bots_route $ai_bots)] } else { [] }

    # compression, headers and basic auth apply to every request that gets this far
    let common = [
        ...(if $d.compress { [(encode_handler)] } else { [] })
        (headers_handler --clacks=$d.clacks $d.headers)
        ...(if $d.auth != false { [(auth_handler $d.auth $opts.users)] } else { [] })
        ...(if $d.auth != false and $d.user_header != "" { [(user_header_handler $d.user_header)] } else { [] })
    ]

    # routes from conf.json, and the default upstream
    let skip = $d.tls_skip_verify
    let path_routes = $d.routes | each {|r| path_route --retry $d.retry --tls-skip-verify=$skip $r $opts.public }
    let default = if ($d.upstream | is-empty) {
        []
    } else {
        [{handle: [(reverse_proxy --retry $d.retry --tls-skip-verify=$skip $d.upstream $d.lb $opts.public)]}]
    }

    {
        match: [{host: (conf hosts $d)}]
        handle: [{
            handler: "subroute"
            # requests pass through these routes in order
            routes: [
                ...$before_routes   # *.before.json files - NOT protected by auth, headers or AI bot blocking
                ...$redirect
                ...$bots
                {handle: $common}
                ...$extra_routes    # other *.json files - after auth and headers, so they cannot bypass them
                ...$path_routes
                ...$default
            ]
        }]
        terminal: true
    }
}

# Build the error route for a domain - shows the maintenance page when upstream servers cannot be reached
export def error_route [
    domain: record  # Normalised domain
    opts: record    # Options record (see conf opts)
]: nothing -> record {
    {
        match: [{
            host: (conf hosts $domain)
            expression: $"{http.error.status_code} in [($maintenance_codes | str join ', ')]"
        }]
        handle: (maintenance_handlers $opts.public)
        terminal: true
    }
}

# Build the route for the proxy server's own domain, which serves files from the public directory
export def proxy_domain_route [opts: record]: nothing -> record {
    let public = $opts.public

    # return 204 (No Content) for favicon.ico unless one has been added to the public directory
    let favicon = {
        match: [{path: ["/favicon.ico"], not: [{file: {root: $public, try_files: ["{http.request.uri.path}"]}}]}]
        handle: [{handler: "static_response", status_code: 204}]
        terminal: true
    }

    # cache static files for a year
    let static = {
        match: [{path: ($static_extensions | each {|x| $"*.($x)" })}]
        handle: [{handler: "headers", response: {set: {"Cache-Control": ["public, max-age=31536000"]}}}]
    }

    {
        match: [{host: [$opts.proxy_domain]}]
        handle: [{
            handler: "subroute"
            routes: [
                {handle: [(encode_handler) (headers_handler --clacks {})]}
                $favicon
                $static
                {handle: [{handler: "file_server", root: $public}]}
            ]
        }]
        terminal: true
    }
}

# Build the catch-all route that redirects requests for unknown hosts to the proxy domain
export def catch_all_route [opts: record]: nothing -> record {
    {
        handle: [{
            handler: "static_response"
            status_code: 301
            headers: {Location: [$"https://($opts.proxy_domain){http.request.uri}"]}
        }]
        terminal: true
    }
}
