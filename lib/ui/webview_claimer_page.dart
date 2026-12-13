import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/free_game.dart';

class WebViewClaimerPage extends StatefulWidget {
  final String title;
  final String initialUrl;
  final StorePlatform platform;
  final bool autoClaimMode;

  const WebViewClaimerPage({
    super.key,
    required this.title,
    required this.initialUrl,
    required this.platform,
    this.autoClaimMode = true,
  });

  @override
  State<WebViewClaimerPage> createState() => _WebViewClaimerPageState();
}

class _WebViewClaimerPageState extends State<WebViewClaimerPage> {
  InAppWebViewController? _controller;
  double _progress = 0;
  String? _statusBanner;
  bool _captchaDetected = false;

  Future<void> _runClaimHelperScript() async {
    if (!widget.autoClaimMode || _controller == null) return;

    if (widget.platform == StorePlatform.steam) {
      final result = await _controller!.evaluateJavascript(source: r'''
        (function() {
          const loginBtn = document.querySelector('a[href*="/login"]');
          if (loginBtn && loginBtn.innerText.toLowerCase().includes('login')) {
            return 'LOGIN_REQUIRED';
          }
          const addBtn = document.querySelector('.btn_addtocart a[href*="addFreeLicense"], a.btn_green_steamui');
          if (addBtn) {
            addBtn.click();
            return 'CLICKED_ADD';
          }
          return 'READY';
        })();
      ''');

      if (!mounted) return;
      if (result == 'LOGIN_REQUIRED') {
        setState(() => _statusBanner = 'Sign in to Steam once to enable one-click claiming.');
      } else if (result == 'CLICKED_ADD') {
        setState(() => _statusBanner = 'Triggered Steam "Add to Account". Confirm success below.');
      }
    } else {
      final result = await _controller!.evaluateJavascript(source: r'''
        (function() {
          const hasCaptcha = !!document.querySelector('iframe[src*="hcaptcha"], iframe[src*="arkoselabs"], iframe[src*="challenge"]');
          if (hasCaptcha) return 'CAPTCHA';

          const buttons = Array.from(document.querySelectorAll('button'));
          const placeOrder = buttons.find(b => /place order/i.test(b.innerText) && !b.disabled);
          if (placeOrder) {
            placeOrder.click();
            return 'PLACED_ORDER';
          }
          const getBtn = buttons.find(b => /^get$/i.test(b.innerText.trim()) && !b.disabled);
          if (getBtn) {
            getBtn.click();
            return 'CLICKED_GET';
          }
          const inLibrary = buttons.find(b => /in library|owned/i.test(b.innerText));
          if (inLibrary) return 'ALREADY_OWNED';
          return 'WAITING';
        })();
      ''');

      if (!mounted) return;
      switch (result) {
        case 'CAPTCHA':
          setState(() {
            _captchaDetected = true;
            _statusBanner = 'CAPTCHA detected — complete the challenge below to finish claiming.';
          });
        case 'CLICKED_GET':
          setState(() => _statusBanner = 'Opened Epic checkout — waiting for Place Order...');
        case 'PLACED_ORDER':
          setState(() => _statusBanner = 'Submitted Epic order. Mark as claimed once confirmed.');
        case 'ALREADY_OWNED':
          setState(() => _statusBanner = 'This title is already in your Epic library.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller?.reload(),
          ),
          if (widget.autoClaimMode)
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(
                _captchaDetected ? ClaimStatus.captchaRequired : ClaimStatus.claimed,
              ),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Mark Claimed'),
            ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: Column(
        children: [
          if (_statusBanner != null)
            MaterialBanner(
              content: Text(_statusBanner!),
              leading: Icon(
                _captchaDetected ? Icons.verified_user_outlined : Icons.info_outline,
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _statusBanner = null),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                cacheEnabled: true,
                incognito: false,
                thirdPartyCookiesEnabled: true,
                domStorageEnabled: true,
              ),
              onWebViewCreated: (controller) => _controller = controller,
              onProgressChanged: (_, progress) {
                setState(() => _progress = progress / 100);
              },
              onLoadStop: (_, __) async {
                await Future<void>.delayed(const Duration(milliseconds: 900));
                await _runClaimHelperScript();
              },
            ),
          ),
        ],
      ),
    );
  }
}
