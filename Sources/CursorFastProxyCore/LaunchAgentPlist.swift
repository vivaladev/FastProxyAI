import Foundation

public enum LaunchAgentPlist {
    public static func xml(singBoxPath: String, configPath: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key>
          <string>\(ProxyCanon.label)</string>
          <key>ProgramArguments</key>
          <array>
            <string>\(xmlEscape(singBoxPath))</string>
            <string>run</string>
            <string>-c</string>
            <string>\(xmlEscape(configPath))</string>
          </array>
          <key>RunAtLoad</key>
          <true/>
          <key>KeepAlive</key>
          <true/>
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
