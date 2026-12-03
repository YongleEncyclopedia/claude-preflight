#!/usr/bin/env python3
"""Build a local copy of the supported Mac client with the workbench interface."""
import argparse
import ctypes
import hashlib
from html.parser import HTMLParser
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

UPSTREAM = "829ae181b721e9ca03c0d3e63af07c9f8033c8e0c728f0cf282c1e4b22421c08"
EXECUTABLE = Path("Contents/MacOS/ClaudeConnect")
MARKER = "ClaudeWorkbenchBuild"


class Interface(HTMLParser):
    def __init__(self, markup):
        super().__init__()
        self.ids = []
        self.controls = []
        self.assets = []
        self.feed(markup)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            self.ids.append(attrs["id"])
        if tag in {"option", "input", "select", "button"} and "compact" not in attrs.get("class", "").split():
            self.controls.append((tag, tuple(sorted(attrs.items()))))
        if tag in {"link", "script"}:
            self.assets.append((tag, attrs))


def exactly_once(page, old, new):
    if page.count(old) != 1:
        raise ValueError("原版页面结构与预期不符。")
    return page.replace(old, new)


def layout(page):
    state = re.search(r'<div id="connection-state".*?</div>', page, re.S).group()
    page = exactly_once(page, state, "")
    page = exactly_once(page, '<div class="connection-box">', state + '<div class="connection-box">')
    page = exactly_once(page, "连接你的 Claude", "网关连接")
    page = exactly_once(page, '<div class="notes">', '<details class="notes"><summary>连接与重试说明</summary>')
    page = exactly_once(page, '</p></div>\r\n</section>', '</p></details>\r\n</section>')
    toggle = '<label><input class="compact" type="checkbox"> 紧凑行距</label>'
    for target in ('<button id="query-summary"', '<button id="query-logs"'):
        page = exactly_once(page, target, toggle + target)
    # Shorter instructions leave space for native controls inside the embedded HTML resource.
    for old, new in [
        ("先开启 VPN 并选择美国节点。检查通过后，才会建立连接。", "选择美国节点后连接。"),
        ("API 密钥另填。客户端要求 /v1 时，在地址末尾添加。", "密钥另填，按需在地址后加 /v1。"),
        ("连续断线超过1分钟，系统通知一次；主动断开或退出后停止重试。", "断线超过1分钟通知一次。断开或退出会停止重试。"),
        ("关闭窗口仍保持连接，从菜单栏图标或 Dock 可重新打开；每次连接都会检查美国出口和 Google。", "关闭窗口会保持连接。点菜单栏或 Dock 重开。每次连接检查美国出口和 Google。"),
        ("代理分流须让检测站点和服务器走同一美国节点，否则检测结果不能代表服务器所见出口。", "检测站点与服务器应走同一美国节点，以免分流影响判断。"),
    ]:
        page = exactly_once(page, old, new)
    return page.replace(">\r\n<", "><")


def replace_resource(data, start, end, content):
    room = end - start
    if len(content) > room:
        raise ValueError(f"界面资源超出原版预留长度 {len(content) - room} 字节。")
    data[start:end] = content.ljust(room, b" ")


def render(original):
    if hashlib.sha256(original).hexdigest() != UPSTREAM:
        raise ValueError("目前仅支持已验证的 Apple Silicon 版 Claude 连接 1.2.0。")
    data = bytearray(original)
    css_start = data.index(b":root{")
    html_start = data.index(b"<!doctype html>", css_start)
    html_end = data.index(b"</html>", html_start) + len(b"</html>")
    before = data[html_start:html_end].decode()
    after = layout(before)
    old, new = Interface(before), Interface(after)
    if sorted(old.ids) != sorted(new.ids) or old.controls != new.controls or old.assets != new.assets:
        raise ValueError("页面控件或资源引用发生意外变化。")
    css = Path(__file__).with_name("workbench.css").read_text()
    css = re.sub(r"\s*([{}:;,])\s*", r"\1", css)
    replace_resource(data, css_start, html_start, css.strip().encode())
    replace_resource(data, html_start, html_end, after.encode())
    return data


def build(source, destination):
    if source == destination or source in destination.parents or destination in source.parents:
        raise ValueError("请选择独立的输出位置。")
    if destination.suffix != ".app":
        raise ValueError("输出路径必须以 .app 结尾。")
    if destination.exists():
        plist = plistlib.loads((destination / "Contents/Info.plist").read_bytes())
        if plist.get(MARKER) != UPSTREAM:
            raise ValueError("目标已存在，请选择其他位置。")
    data = render((source / EXECUTABLE).read_bytes())
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".claude-workbench-", dir=destination.parent) as tmp:
        app = Path(tmp) / destination.name
        subprocess.run(["/usr/bin/ditto", source, app], check=True)
        (app / EXECUTABLE).write_bytes(data)
        plist_path = app / "Contents/Info.plist"
        plist = plistlib.loads(plist_path.read_bytes())
        plist[MARKER] = UPSTREAM
        plist["CFBundleDisplayName"] = "Claude 连接 工作台"
        plist_path.write_bytes(plistlib.dumps(plist))
        subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", app], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", app], check=True)
        if destination.exists():
            # Darwin RENAME_SWAP keeps an existing workbench install intact if replacement fails.
            libc = ctypes.CDLL(None, use_errno=True)
            if libc.renamex_np(bytes(app), bytes(destination), 2) != 0:
                raise OSError(ctypes.get_errno(), "无法替换现有工作台。")
        else:
            app.rename(destination)
    print(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path("/Applications/Claude 连接.app"))
    parser.add_argument("--output", type=Path, default=Path.home() / "Applications/Claude 连接 工作台.app")
    opts = parser.parse_args()
    try:
        build(opts.source.resolve(strict=True), opts.output.expanduser().resolve())
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")
