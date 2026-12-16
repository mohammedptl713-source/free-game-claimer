import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/free_game.dart';
import '../services/database_service.dart';
import '../services/update_service.dart';
import '../services/widget_bridge.dart';
import 'glass_widgets.dart';

class WebViewClaimerPage extends StatefulWidget {
  final String title;
  final String initialUrl;
  final StorePlatform platform;
  final bool autoClaimMode;
  final String? queueProgress;

  const WebViewClaimerPage({
    super.key,
    required this.title,
    required this.initialUrl,
    required this.platform,
    this.autoClaimMode = true,
    this.queueProgress,
  });

  @override
  State<WebViewClaimerPage> createState() => _WebViewClaimerPageState();
}

class _WebViewClaimerPageState extends State<WebViewClaimerPage> {
  InAppWebViewController? _controller;
  double _progress = 0;
  String _statusText = 'Loading store page...';
  bool _captchaDetected = false;
  bool _alreadyOwned = false;

  Future<void> _runClaimHelperScript() async {
    if (!widget.autoClaimMode || UpdateService.isPlayStoreBuild || _controller == null) return;
    final optIn = await DatabaseService.instance.getSetting('assisted_claim', '0');
    if (optIn != '1') return;

    if (widget.platform == StorePlatform.steam) {
      final result = await _controller!.evaluateJavascript(source: r'''
        (function() {
          const loginBtn = document.querySelector('a[href*="/login"]');
          if (loginBtn && /login|sign in/i.test(loginBtn.innerText)) {
            return 'LOGIN_REQUIRED';
          }
          const owned = document.querySelector('.already_in_library, .game_area_already_owned');
          if (owned) return 'ALREADY_OWNED';
          const addBtn = document.querySelector('.btn_addtocart a[href*="addFreeLicense"], a.btn_green_steamui');
          if (addBtn) {
            addBtn.click();
            return 'CLICKED_ADD';
          }
          return 'READY';
        })();
      ''');

      if (!mounted) return;
      setState(() {
        switch (result) {
          case 'LOGIN_REQUIRED':
            _statusText = 'Sign in to Steam once to save your session.';
          case 'ALREADY_OWNED':
            _alreadyOwned = true;
            _statusText = 'Already in your Steam library!';
          case 'CLICKED_ADD':
            _statusText = 'Clicked "Add to Account" — confirm success, then tap Done.';
          default:
            _statusText = 'Scroll and tap "Add to Account" if needed.';
        }
      });
    } else if (widget.platform == StorePlatform.epic) {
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
          return 'READY';
        })();
      ''');

      if (!mounted) return;
      setState(() {
        switch (result) {
          case 'CAPTCHA':
            _captchaDetected = true;
            _statusText = 'CAPTCHA detected — complete it below to finish.';
          case 'CLICKED_GET':
            _statusText = 'Clicked "Get" — waiting for checkout screen...';
          case 'PLACED_ORDER':
            _statusText = 'Clicked "Place Order" — tap Mark Claimed once done.';
          case 'ALREADY_OWNED':
            _alreadyOwned = true;
            _statusText = 'Already in your Epic Games library!';
          default:
            _statusText = 'Ready — tap Get or use Auto-Click below.';
        }
      });
    } else {
      if (!mounted) return;
      setState(() {
        _statusText = 'Complete the giveaway claim on screen, then tap Mark Claimed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final accent = switch (widget.platform) {
      StorePlatform.steam => const Color(0xFF0EA5E9),
      StorePlatform.epic => const Color(0xFFA855F7),
      StorePlatform.gog => const Color(0xFFEC4899),
      StorePlatform.other => const Color(0xFFF59E0B),
    };

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.queueProgress != null)
              Text(widget.queueProgress!, style: TextStyle(fontSize: 11, color: accent)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _controller?.reload(),
          ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress, color: accent),
              )
            : null,
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          cacheEnabled: true,
          incognito: false,
          thirdPartyCookiesEnabled: true,
          domStorageEnabled: true,
        ),
        onWebViewCreated: (controller) => _controller = controller,
        onProgressChanged: (_, progress) => setState(() => _progress = progress / 100),
        onLoadStop: (_, __) async {
          await Future<void>.delayed(const Duration(milliseconds: 950));
          await _runClaimHelperScript();
        },
      ),
      bottomNavigationBar: widget.autoClaimMode
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: GlassContainer(
                  borderRadius: 20,
                  strong: true,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _captchaDetected
                                ? Icons.shield_outlined
                                : _alreadyOwned
                                    ? Icons.verified_rounded
                                    : Icons.bolt_rounded,
                            size: 16,
                            color: _captchaDetected
                                ? const Color(0xFFF59E0B)
                                : _alreadyOwned
                                    ? const Color(0xFF22C55E)
                                    : accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusText,
                              style: TextStyle(fontSize: 12.5, color: g.textPrimary),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _runClaimHelperScript,
                            icon: const Icon(Icons.touch_app_rounded, size: 17),
                            label: const Text('Auto-Click'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: _captchaDetected
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF22C55E),
                                foregroundColor: Colors.black,
                              ),
                              onPressed: () => Navigator.of(context).pop(
                                _captchaDetected
                                    ? ClaimStatus.captchaRequired
                                    : ClaimStatus.claimed,
                              ),
                              icon: Icon(
                                widget.queueProgress != null
                                    ? Icons.skip_next_rounded
                                    : Icons.check_circle_rounded,
                                size: 18,
                              ),
                              label: Text(
                                widget.queueProgress != null
                                    ? 'Claimed • Next'
                                    : 'Mark Claimed',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
