// Exercise the built workbench in WebKit against the loopback fixture server.
import AppKit
import WebKit

let app = NSApplication.shared
let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 1180, height: 820), configuration: config)
let script = #"""
const el = id => document.getElementById(id);
const assert = (ok, label) => { if (!ok) throw Error(label); };
const until = async (fn, label) => {
    for (let i = 0; i < 80; i++) {
        if (fn()) return;
        await new Promise(r => setTimeout(r, 30));
    }
    throw Error(label);
};
const tab = name => {
    document.querySelector('[data-tab="'+name+'"]').click();
    assert(!el(name).hidden && document.querySelectorAll('.page:not([hidden])').length === 1, name);
};
await until(() => el('status').textContent === '测试已连接', 'status');
assert(getComputedStyle(document.querySelector('main')).display === 'grid', 'workbench CSS');
assert(el('connection-state').nextElementSibling.className === 'connection-box', 'status placement');
tab('summary');
el('query-summary').click();
await until(() => el('summary-state').textContent.includes('查询成功'), 'quota query');
assert(el('summary-table').textContent.includes('Fable 7天'), 'Max quota');
assert(el('metrics').textContent.includes('42'), 'metrics');
for (const option of el('section').options) {
    el('section').value = option.value;
    el('section').dispatchEvent(new Event('change'));
    assert(el('summary-table').textContent.trim().length > 0, option.value);
}
tab('logs');
el('outcome').value = 'failed';
el('query-logs').click();
await until(() => el('log-detail').textContent.includes('fixture-first'), 'log filtering / detail');
const cell = el('logs-table').querySelector('td');
const regular = parseFloat(getComputedStyle(cell).paddingTop);
el('logs').querySelector('.compact').click();
assert(parseFloat(getComputedStyle(cell).paddingTop) < regular, 'compact rows');
el('next').click();
await until(() => el('log-detail').textContent.includes('fixture-next'), 'next page');
el('previous').click();
await until(() => el('log-detail').textContent.includes('fixture-first'), 'previous page');
tab('connection');
return "WebKit: connection status, quota, six views, filtered logs, details, pagination, compact rows";
"""#

final class Runner: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            switch result {
            case .success(let value): print(value); exit(0)
            case .failure(let error): print(error); exit(1)
            }
        }
    }
}
let runner = Runner()
page.navigationDelegate = runner
page.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
DispatchQueue.main.asyncAfter(deadline: .now() + 20) { print("WebKit test timeout"); exit(1) }
app.run()
