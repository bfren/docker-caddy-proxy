use bf
use bf-proxy
use bf-s6
bf env load

# Create and update PEM files for other containers now, then every 15 minutes to pick up new and renewed certificates
def main [] {
    # ch.d has already been applied, so on the first start this directory would belong to root until the next restart, and
    # the cron job could not add a directory for a new host name
    let certs = bf env PROXY_CERTS
    mkdir $certs
    bf ch --owner www:www --mode 0700 $certs

    let hosts = bf-proxy pem conf_hosts (bf-proxy conf read)
    bf-proxy pem sync (bf env PROXY_STORAGE) $certs $hosts

    # cron runs jobs as root, but www owns everything this reads and writes, so it does not need root
    bf-s6 crontab add --min "*/15" "s6-setuidgid www proxy-pem"
}
