import { GITHUB_URL, SUPPORT_EMAIL } from "../config.ts";
import type { Lang } from "../lib/i18n.ts";

export const DOC_SLUGS = ["privacy", "terms", "support"] as const;
export type DocSlug = (typeof DOC_SLUGS)[number];

type Doc = { title: string; updated?: string; lead: string; sections: [heading: string, body: string][] };

const en: Record<DocSlug, Doc> = {
  privacy: {
    title: "Privacy Policy",
    updated: "Last updated: January 2, 2027",
    lead: "AirClipboard has no accounts, ads or analytics. We don't operate a server that receives your clipboard.",
    sections: [
      ["Your clipboard content", "Content is encrypted on your device before it is sent to your other devices. It travels directly over your local network or Tailscale, or through a relay that you or someone you trust hosts."],
      ["What a relay can see", "A relay handles encrypted content and cannot read it. It keeps the latest encrypted item for each channel in memory for a limited time. Whoever runs the relay can see connection details such as IP addresses, timing and message sizes."],
      ["What stays on your devices", "The apps store your pairing secret, settings and recent clipboard history locally. History can include anything you copied, so protect your devices as you would any place that holds sensitive information."],
      ["iPhone permissions", "The camera scans pairing QR codes. Local network access finds and connects to your computers. Photos access saves images and videos you receive. Paste access reads the clipboard when you choose to send it."],
      ["Guest links", "A guest link contains its own temporary key in the part of the URL that browsers don't send to the server. Anyone with the full link can use it until it expires, is read or is closed."],
      ["Other services", "This website, downloads and update checks are served by GitHub, which may log IP addresses. Beta testing is run through Apple's TestFlight, which shares crash reports and the feedback you submit with us. Each company's own privacy policy applies."],
      ["Contact", `Questions about privacy? Email ${SUPPORT_EMAIL}.`],
    ],
  },
  terms: {
    title: "Terms of Use",
    updated: "Last updated: January 2, 2027",
    lead: "By using AirClipboard, you agree to these terms.",
    sections: [
      ["License", "The source code is available under the MIT license. The iOS app is also covered by Apple's standard license agreement and, during the beta, the TestFlight terms."],
      ["Your responsibilities", "Only send content you have the right to share, and don't use AirClipboard to break the law or harm others. You are responsible for your devices, your pairing codes and any relay you run."],
      ["Beta software", "AirClipboard is under active development. Features may change, and sync may fail or be interrupted. Don't use it as the only copy of anything important."],
      ["No warranty", "AirClipboard is provided \"as is\", without warranties of any kind. To the extent permitted by law, the developer is not liable for losses arising from its use."],
      ["Contact", `Questions about these terms? Email ${SUPPORT_EMAIL}.`],
    ],
  },
  support: {
    title: "Support",
    lead: "Email us or open an issue on GitHub. Please don't include pairing codes, guest links or private clipboard content.",
    sections: [
      ["Pair an iPhone", "Install AirClipboard on your Mac or Linux computer and open its pairing QR code. In the iPhone app, scan the code and confirm."],
      ["My iPhone can't find my computer", "Check that both devices are on the same network and that AirClipboard is running on the computer. On the iPhone, make sure Local Network access is on for AirClipboard in Settings › Privacy & Security. Guest Wi-Fi networks often block devices from reaching each other."],
      ["iPhone keeps asking for permission to paste", "Go to Settings › Apps › AirClipboard › Paste from Other Apps and choose Allow."],
      ["Set up Back Tap", "In Shortcuts, create a shortcut with AirClipboard's Push Clipboard action. Then go to Settings › Accessibility › Touch › Back Tap and assign it."],
      ["A large file won't send", "Files over 4 MiB need a direct local network connection. The limit is 1 GiB per file."],
      ["I lost a paired device", "Re-key the channel from a computer, then pair your remaining devices again. The lost device can no longer receive new content."],
    ],
  },
};

const zh: Record<DocSlug, Doc> = {
  privacy: {
    title: "隐私政策",
    updated: "最近更新：2027 年 1 月 2 日",
    lead: "AirClipboard 没有账号、广告或统计分析。我们不运营任何接收你剪贴板内容的服务器。",
    sections: [
      ["你的剪贴板内容", "内容会先在设备上加密，再发送到你的其他设备。传输方式是局域网或 Tailscale 直连，或经过由你或你信任的人部署的中继。"],
      ["中继能看到什么", "中继只处理加密内容，无法读取。它会在内存中限时保留每个频道最新的一条加密内容。中继的运营者可以看到 IP 地址、时间和消息大小等连接信息。"],
      ["保存在设备上的数据", "应用会在本地保存配对密钥、设置和最近的剪贴板历史。历史可能包含你复制过的任何内容，请像保护其他敏感信息一样保护你的设备。"],
      ["iPhone 权限", "相机用于扫描配对二维码；本地网络用于发现和连接你的电脑；照片权限用于保存收到的图片和视频；粘贴权限用于在你选择发送时读取剪贴板。"],
      ["访客链接", "访客链接自带临时密钥，位于网址中浏览器不会发给服务器的部分。在链接过期、被读取或被关闭之前，任何拿到完整链接的人都可以使用它。"],
      ["其他服务", "本网站、下载和更新检查由 GitHub 提供，GitHub 可能记录 IP 地址。测试版通过 Apple 的 TestFlight 分发，TestFlight 会把崩溃报告和你提交的反馈提供给我们。这些服务适用各自的隐私政策。"],
      ["联系我们", `如有隐私方面的问题，请发邮件至 ${SUPPORT_EMAIL}。`],
    ],
  },
  terms: {
    title: "使用条款",
    updated: "最近更新：2027 年 1 月 2 日",
    lead: "使用 AirClipboard 即表示你同意以下条款。",
    sections: [
      ["许可", "源代码以 MIT 许可证提供。iOS 应用同时适用 Apple 标准许可协议；测试期间还适用 TestFlight 条款。"],
      ["你的责任", "请只发送你有权分享的内容，不要用 AirClipboard 从事违法或伤害他人的行为。你需要自行保管设备和配对码，并对自己部署的中继负责。"],
      ["测试阶段", "AirClipboard 仍在积极开发中，功能可能变化，同步也可能失败或中断。请勿把它当作重要内容的唯一副本。"],
      ["免责声明", "AirClipboard 按“现状”提供，不作任何形式的保证。在法律允许的范围内，开发者不对因使用它造成的损失承担责任。"],
      ["联系我们", `如对条款有疑问，请发邮件至 ${SUPPORT_EMAIL}。`],
    ],
  },
  support: {
    title: "技术支持",
    lead: "可以发邮件，或在 GitHub 提交 issue。请不要附上配对码、访客链接或私密的剪贴板内容。",
    sections: [
      ["配对 iPhone", "在 Mac 或 Linux 电脑上安装 AirClipboard，打开配对二维码，然后在 iPhone 应用中扫码并确认。"],
      ["iPhone 找不到电脑", "请确认两台设备在同一网络，且电脑上的 AirClipboard 正在运行。在 iPhone 的“设置 › 隐私与安全性”中，确认已允许 AirClipboard 访问本地网络。访客 Wi-Fi 通常会阻止设备互相连接。"],
      ["iPhone 总是询问是否允许粘贴", "前往“设置 › App › AirClipboard › 从其他 App 粘贴”，选择“允许”。"],
      ["设置轻点背面", "在“快捷指令”中，用 AirClipboard 的推送剪贴板操作新建一个快捷指令，再到“设置 › 辅助功能 › 触控 › 轻点背面”中指定它。"],
      ["大文件发送失败", "超过 4 MiB 的文件需要局域网直连，单个文件上限为 1 GiB。"],
      ["已配对的设备丢失了", "在电脑上重置频道密钥，然后重新配对其余设备。丢失的设备将无法再接收新内容。"],
    ],
  },
};

export const DOCS: Record<Lang, Record<DocSlug, Doc>> = { en, zh };
export const ISSUES_URL = `${GITHUB_URL}/issues`;
