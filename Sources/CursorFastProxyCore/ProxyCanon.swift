public enum ProxyCanon {
    public static let label = "ru.local.cursor-singbox"
    public static let listenHost = "127.0.0.1"
    public static let listenPort = 18081
    public static let serverPort = 8443
    public static let sni = "www.cloudflare.com"
    public static let proxyURL = "http://127.0.0.1:18081"
    public static let noProxy = "localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"
    public static let bypassList = "<local>;*.local;10.*;192.168.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*"
    public static let settingsKeys = [
        "http.proxy",
        "http.proxySupport",
        "http.noProxy",
        "cursor.general.disableHttp2",
    ]
    public static let argvKeys = [
        "proxy-server",
        "proxy-bypass-list",
    ]
}
