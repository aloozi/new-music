import WebKit

final class Transport: NSObject, WKScriptMessageHandlerWithReply, URLSessionTaskDelegate,
  @unchecked Sendable
{
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
  @MainActor func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping (Any?, String?) -> Void
  ) {
    guard let m = message.body as? [String: Any], let s = m["url"] as? String,
      let url = URL(string: s), url.scheme == "https", let host = url.host, host.contains("."),
      !host.hasSuffix(".local"), host.last?.isLetter == true
    else {
      replyHandler(nil, "HTTPS only")
      return
    }
    var request = URLRequest(url: url, timeoutInterval: 9)
    if m["method"] as? String == "POST" {
      request.httpMethod = "POST"
      request.httpBody = (m["body"] as? String)?.data(using: .utf8)
    }
    for (key, value) in m["headers"] as? [String: String] ?? [:]
    where ["content-type", "accept", "user-agent", "authorization", "referer"].contains(
      key.lowercased())
    {
      request.setValue(value, forHTTPHeaderField: key)
    }
    Task {
      let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
      defer { session.finishTasksAndInvalidate() }
      do {
        let (data, response) = try await session.data(for: request)
        guard data.count < 2_000_000, let http = response as? HTTPURLResponse else {
          replyHandler(nil, "invalid")
          return
        }
        replyHandler(
          ["statusCode": http.statusCode, "body": String(decoding: data, as: UTF8.self)], nil)
      } catch { replyHandler(nil, "network") }
    }
  }
}

@MainActor final class Source: NSObject, WKNavigationDelegate {
  let web: WKWebView
  var done: ((URL?) -> Void)?
  var params = [String: Any]()
  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.addScriptMessageHandler(
      Transport(), contentWorld: .page, name: "fetchLX")
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    web.navigationDelegate = self
  }
  func resolve(_ code: String, _ song: Song, _ callback: @escaping (URL?) -> Void) {
    done = callback
    params = ["code": code, "sid": song.id, "title": song.title, "artist": song.artist]
    web.loadHTMLString(
      "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; script-src 'unsafe-eval' 'unsafe-inline'\">",
      baseURL: nil)
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(15))
      self?.finish(nil)
    }
  }
  func finish(_ url: URL?) {
    let callback = done
    done = nil
    callback?(url)
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard done != nil else { return }
    web.callAsyncJavaScript(
      """
      let handler,ready;
      const init=new Promise(r=>ready=r);
      window.lx={version:'2.0.0',env:'desktop',EVENT_NAMES:{request:'request',inited:'inited',updateAlert:'updateAlert'},
       on:async(e,f)=>{if(e==='request')handler=f},
       send:async(e,d)=>{if(e==='inited')ready(d)},
       request:(url,o,cb)=>{
        let cancelled=false;
        window.webkit.messageHandlers.fetchLX.postMessage({url,method:(o.method||'GET').toUpperCase(),headers:o.headers||{},body:typeof o.body==='string'?o.body:JSON.stringify(o.body||{})}).then(r=>{
         try{r.body=JSON.parse(r.body)}catch{}
         if(!cancelled)cb(null,r,r.body)
        },e=>{if(!cancelled)cb(e)});
        return ()=>cancelled=true
       }};
      (0,eval)(code);
      const meta=await init;
      const wy=meta.sources.wy;
      const quality=wy.qualitys?.includes('128k')?'128k':wy.qualitys?.[0]||'128k';
      return await handler({source:'wy',action:'musicUrl',info:{type:quality,musicInfo:{songmid:sid,id:sid,name:title,singer:artist,source:'wy'}}});
      """, arguments: params, in: nil, in: .page
    ) { [weak self] result in
      if case .success(let value) = result, let s = value as? String, let u = URL(string: s),
        u.scheme == "https"
      {
        self?.finish(u)
      } else {
        self?.finish(nil)
      }
    }
  }
}
