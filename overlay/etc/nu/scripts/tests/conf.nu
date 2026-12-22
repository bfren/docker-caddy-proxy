use std/assert
use ../bf-proxy/conf.nu *
use helpers.nu


#======================================================================================================================
# normalise
#======================================================================================================================

export def normalise__loads_v7_domain_definition [] {
    let input = {primary: "Example.com", upstream: "http://example:5000", aliases: ["www.example.com" "ex.com"], custom: true}

    let result = normalise $input (helpers opts)

    assert equal "example.com" $result.primary
    assert equal ["www.example.com" "ex.com"] $result.aliases
    assert equal ["http://example:5000"] $result.upstream
    assert equal true $result.custom
}

export def normalise__applies_defaults_from_opts [] {
    let opts = helpers opts | update challenge "dns" | update redirect_to_primary true

    let result = normalise {primary: "a.test", upstream: "http://a"} $opts

    assert equal "dns" $result.challenge
    assert equal true $result.redirect_to_primary
    assert equal false $result.custom
    assert equal false $result.auth
    assert equal "" $result.user_header
    assert equal [] $result.aliases
    assert equal [] $result.routes
    assert equal true $result.clacks
    assert equal true $result.compress
    assert equal false $result.tls_skip_verify
    assert equal "" $result.dns_override
}

export def normalise__tls_skip_verify_can_be_enabled [] {
    let result = normalise {primary: "a.test", upstream: "https://a", tlsSkipVerify: true} (helpers opts)

    assert equal true $result.tls_skip_verify
}

export def normalise__clacks_can_be_disabled [] {
    let result = normalise {primary: "a.test", upstream: "http://a", clacks: false} (helpers opts)

    assert equal false $result.clacks
}

export def normalise__domain_values_override_defaults [] {
    let opts = helpers opts | update redirect_to_primary true

    let result = normalise {primary: "a.test", upstream: "http://a", challenge: "dns", redirectToPrimary: false} $opts

    assert equal "dns" $result.challenge
    assert equal false $result.redirect_to_primary
}

export def normalise__accepts_list_of_upstreams [] {
    let result = normalise {primary: "a.test", upstream: ["http://a" "http://b"]} (helpers opts)

    assert equal ["http://a" "http://b"] $result.upstream
}


#======================================================================================================================
# validate
#======================================================================================================================

export def validate__returns_no_errors_for_valid_domains [] {
    let domains = [(helpers domain "a.test") (helpers domain "b.test")]

    let result = validate $domains (helpers opts)

    assert equal [] $result
}

export def validate__requires_primary [] {
    let domains = [(helpers domain "")]

    let result = validate $domains (helpers opts)

    assert ($result | any {|x| $x | str contains "primary must be set" })
}

export def validate__requires_upstream_unless_custom [] {
    let opts = helpers opts
    let no_upstream = normalise {primary: "a.test"} $opts
    let custom = normalise {primary: "b.test", custom: true} $opts

    let result = validate [$no_upstream $custom] $opts

    assert equal 1 ($result | length)
    assert str contains ($result | first) "a.test: upstream must be set"
}

export def validate__rejects_duplicate_hosts [] {
    let opts = helpers opts
    let a = normalise {primary: "a.test", upstream: "http://a", aliases: ["www.a.test"]} $opts
    let b = normalise {primary: "b.test", upstream: "http://b", aliases: ["www.a.test"]} $opts

    let result = validate [$a $b] $opts

    assert ($result | any {|x| $x | str contains "duplicates: www.a.test" })
}

export def validate__rejects_proxy_domain_as_site [] {
    let result = validate [(helpers domain "proxy.test")] (helpers opts)

    assert ($result | any {|x| $x | str contains "duplicates: proxy.test" })
}

export def validate__rejects_wildcard_with_http_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", aliases: ["*.a.test"]} $opts

    let result = validate [$d] $opts

    assert ($result | any {|x| $x | str contains "require the dns challenge" })
}

export def validate__allows_wildcard_with_dns_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", aliases: ["*.a.test"], challenge: "dns"} $opts

    let result = validate [$d] $opts

    assert equal [] $result
}

export def validate__allows_dns_override_domain_with_dns_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", challenge: "dns", dnsOverrideDomain: " B.Acme.Test "} $opts

    let result = validate [$d] $opts

    assert equal "b.acme.test" $d.dns_override
    assert equal [] $result
}

export def validate__dns_override_domain_requires_dns_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", dnsOverrideDomain: "b.acme.test"} $opts

    let result = validate [$d] $opts

    assert equal ["a.test: dnsOverrideDomain requires the dns challenge."] $result
}

export def normalise__delegates_dns_challenge_to_override_zone [] {
    let opts = helpers opts | update dns_override_zone "acme.test"

    let dns = normalise {primary: " Send.A.Test ", upstream: "http://a", challenge: "dns"} $opts
    let http = normalise {primary: "a.test", upstream: "http://a"} $opts

    assert equal "send.a.test.acme.test" $dns.dns_override
    assert equal "" $http.dns_override
    assert equal [] (validate [$http] $opts)
}

export def normalise__domain_dns_override_domain_replaces_override_zone [] {
    let opts = helpers opts | update challenge "dns" | update dns_override_zone "acme.test"

    let other = normalise {primary: "a.test", upstream: "http://a", dnsOverrideDomain: "c.acme.test"} $opts
    let disabled = normalise {primary: "a.test", upstream: "http://a", dnsOverrideDomain: ""} $opts

    assert equal "c.acme.test" $other.dns_override
    assert equal "" $disabled.dns_override
}

export def validate__dns_override_domain_must_be_a_host_name [] {
    let opts = helpers opts
    let invalid = ["https://b.acme.test" "*.acme.test" "acme" "b.acme.test/x" "b..acme.test"]

    $invalid | each {|x|
        let d = normalise {primary: "a.test", upstream: "http://a", challenge: "dns", dnsOverrideDomain: $x} $opts
        let result = validate [$d] $opts
        assert ($result | any {|e| $e | str contains "must be a host name" }) $"($x) should be rejected"
    } | ignore
}

export def validate__checks_retry_duration [] {
    let opts = helpers opts
    let valid = ["5s" "500ms" "1m" "0s" ""] | each {|r| normalise {primary: "a.test", upstream: "http://a", retry: $r} $opts }
    let invalid = normalise {primary: "b.test", upstream: "http://b", retry: "5 seconds"} $opts

    assert equal [] (validate $valid $opts | where {|e| $e =~ "retry" })
    assert ((validate [$invalid] $opts) | any {|e| $e =~ "retry '5 seconds' must be a duration" })
}

export def normalise__uses_default_retry [] {
    let result = normalise {primary: "a.test", upstream: "http://a"} (helpers opts)

    assert equal "5s" $result.retry
}

export def validate__rejects_unknown_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", challenge: "tls"} $opts

    let result = validate [$d] $opts

    assert ($result | any {|x| $x | str contains "challenge must be one of" })
}

export def validate__rejects_unknown_auth_users [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", auth: ["bob" "alice"]} $opts

    let result = validate [$d] $opts

    assert ($result | any {|x| $x | str contains "unknown auth users alice" })
}

export def validate__rejects_auth_that_is_not_a_bool_or_list [] {
    # a single name would otherwise let every user in
    let opts = helpers opts
    let message = "auth must be true, false or a list of user names"
    let check = {|auth| validate [(normalise {primary: "a.test", upstream: "http://a", auth: $auth} $opts)] $opts }

    assert (do $check "bob" | any {|x| $x | str contains $message })
    assert not (do $check true | any {|x| $x | str contains $message })
    assert not (do $check false | any {|x| $x | str contains $message })
    assert not (do $check ["bob"] | any {|x| $x | str contains $message })
}

export def validate__rejects_user_header_without_auth [] {
    let opts = helpers opts
    let check = {|auth| validate [(normalise {primary: "a.test", upstream: "http://a", auth: $auth, userHeader: "X-User"} $opts)] $opts }

    assert equal ["a.test: userHeader requires auth."] (do $check false)
    assert equal [] (do $check true)
    assert equal [] (do $check ["bob"])
}

export def validate__rejects_invalid_user_header [] {
    let opts = helpers opts
    let message = "userHeader must be a header name"
    let check = {|name| validate [(normalise {primary: "a.test", upstream: "http://a", auth: true, userHeader: $name} $opts)] $opts }

    for name in ["X User" "X-User:" "X-User\n" "{http.auth.user.id}" " " true 1 ["X-User"]] {
        assert (do $check $name | any {|x| $x | str contains $message }) $"($name | to json) should be rejected"
    }
    for name in ["X-Authentik-Username" "Remote_User" "" null] {
        assert equal [] (do $check $name)
    }
}

export def validate__checks_routes [] {
    let opts = helpers opts
    let routes = [{path: "/a", upstream: "http://a", redirect: "https://b"} {path: "/b"} {path: "/c", upstream: "ftp://c"}]
    let d = normalise {primary: "a.test", upstream: "http://a", routes: $routes} $opts

    let result = validate [$d] $opts

    assert equal 3 ($result | length)
}


#======================================================================================================================
# failures
#======================================================================================================================

export def failures__returns_messages_for_failed_rules_only [] {
    let result = failures [[true "first failed"] [false "passed"] [true "second failed"]]

    assert equal ["first failed." "second failed."] $result
}

export def failures__adds_prefix [] {
    let result = failures --prefix "a.test" [[true "failed"]]

    assert equal ["a.test: failed."] $result
}


#======================================================================================================================
# as_list
#======================================================================================================================

export def as_list__converts_values_to_lists [] {
    assert equal [] (null | as_list)
    assert equal [] ("  " | as_list)
    assert equal ["http://a"] ("http://a" | as_list)
    assert equal ["http://a" "http://b"] (["http://a" "" "http://b"] | as_list)
}


#======================================================================================================================
# check_upstream
#======================================================================================================================

export def check_upstream__accepts_http_and_https [] {
    assert equal [] (check_upstream "http://app:5000" "x")
    assert equal [] (check_upstream "https://app" "x")
    assert equal [] (check_upstream "http://app/" "x")
}

export def check_upstream__rejects_invalid_upstreams [] {
    assert equal 1 (check_upstream "ftp://app" "x" | length)
    assert equal 1 (check_upstream "http://app/path" "x" | length)
    assert equal 1 (check_upstream "not a url" "x" | length)
}


#======================================================================================================================
# check_env
#======================================================================================================================

export def check_env__requires_proxy_domain_and_email [] {
    let opts = helpers opts | update proxy_domain "" | update email ""

    let result = check_env [] $opts

    assert equal 2 ($result | length)
}

export def check_env__does_not_require_email_with_internal_ca [] {
    let opts = helpers opts | update email "" | update internal_ca true

    let result = check_env [] $opts

    assert equal [] $result
}

export def check_env__checks_dns_override_zone [] {
    let result = check_env [] (helpers opts | update dns_override_zone "*.acme.test")

    assert ($result | any {|e| $e | str contains "BF_PROXY_DNS_OVERRIDE_ZONE" })
}

export def delegated_name__adds_host_to_override_zone [] {
    let opts = helpers opts | update dns_override_zone "acme.test"

    assert equal "send.a.test.acme.test" (delegated_name "send.a.test" $opts)
    assert equal "" (delegated_name "" $opts)
    assert equal "" (delegated_name "send.a.test" (helpers opts))
}

export def check_env__requires_token_for_dns_challenge [] {
    let opts = helpers opts
    let d = normalise {primary: "a.test", upstream: "http://a", challenge: "dns"} $opts

    let without = with-env {BF_PROXY_HETZNER_TOKEN: ""} { check_env [$d] $opts }
    let with = with-env {BF_PROXY_HETZNER_TOKEN: "token"} { check_env [$d] $opts }

    assert ($without | any {|x| $x | str contains "BF_PROXY_HETZNER_TOKEN" })
    assert equal [] $with
}

export def check_env__rejects_unknown_dns_provider [] {
    let result = check_env [] (helpers opts | update dns_provider "route53")

    assert ($result | any {|x| $x | str contains "BF_PROXY_DNS_PROVIDER" })
}

export def check_env__checks_dns_ttl [] {
    let valid = check_env [] (helpers opts | update dns_ttl "60s")
    let invalid = check_env [] (helpers opts | update dns_ttl "60")

    assert equal [] $valid
    assert ($invalid | any {|x| $x | str contains "BF_PROXY_DNS_TTL" })
}


#======================================================================================================================
# load
#======================================================================================================================

export def load__returns_empty_list_when_file_does_not_exist [] {
    let result = load "/tmp/does-not-exist.json" (helpers opts)

    assert equal [] $result
}

export def load__loads_and_normalises_domains [] {
    let path = mktemp --suffix .json
    {
        "$schema": "https://schemas.bfren.dev/docker/nginx-proxy/domains.json"
        domains: [
            {primary: "example.com", upstream: "http://example:5000", aliases: ["www.example.com"], custom: true}
            {primary: "test.com", upstream: "http://test"}
        ]
    } | to json | save --force $path

    let result = load $path (helpers opts)

    assert equal ["example.com" "test.com"] ($result | get primary)
    assert equal [true false] ($result | get custom)
}


#======================================================================================================================
# open_json / read
#======================================================================================================================

export def open_json__returns_parsed_json [] {
    let path = mktemp --suffix .json
    {a: 1} | to json | save --force $path

    assert equal {a: 1} (open_json $path test)
}

export def open_json__errors_on_invalid_json [] {
    let path = mktemp --suffix .json
    "{not json" | save --force $path

    let result = try { open_json $path test ; "no error" } catch { "error" }

    assert equal "error" $result
}

export def read__returns_options_domains_and_errors [] {
    let path = mktemp --suffix .json
    {domains: [{primary: "a.test", upstream: "http://a"} {primary: "b.test"}]} | to json | save --force $path
    let e = {BF_PROXY_CONF: $path, BF_PROXY_DOMAIN: "proxy.test", BF_PROXY_LETS_ENCRYPT_EMAIL: "a@b.test"}

    let result = with-env $e { read }

    assert equal "proxy.test" $result.opts.proxy_domain
    assert equal ["a.test" "b.test"] ($result.domains | get primary)
    assert equal ["b.test: upstream must be set."] $result.errors
}
