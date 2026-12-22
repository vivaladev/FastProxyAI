import Foundation

public enum LaunchAgentPlist {
    public static func xml(singBoxPath: String, configPath: String, sshHelper: String? = nil) -> String {
        let args = sshHelper.map { [$0, "--ssh-socks"] } ?? [singBoxPath, "run", "-c", configPath]
        let keepAlive = sshHelper == nil ? "<true/>" : "<dict><key>SuccessfulExit</key><false/></dict>"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key>
          <string>\(ProxyCanon.label)</string>
          <key>ProgramArguments</key>
          <array>
            \(args.map { "<string>\(xmlEscape($0))</string>" }.joined(separator: "\n"))
          </array>
          <key>RunAtLoad</key>
          <true/>
          <key>KeepAlive</key>
          \(keepAlive)
          <key>ThrottleInterval</key>
          <integer>10</integer>
          <key>StandardOutPath</key>
          <string>/tmp/cursor-singbox.log</string>
          <key>StandardErrorPath</key>
          <string>/tmp/cursor-singbox.err</string>
        </dict>
        </plist>
        """
    }

    static func xmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
