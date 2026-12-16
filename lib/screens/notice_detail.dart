import 'dart:convert';
import 'dart:async';
import 'shortlist_counts.dart';
import 'shortlist_profiles.dart';
import 'package:noticeboard/bloc/list_notices_bloc.dart';
import 'package:noticeboard/bloc/notice_detail_bloc.dart';
import 'package:noticeboard/enum/current_widget_enum.dart';
import 'package:noticeboard/enum/notice_content_enum.dart';
import 'package:noticeboard/routes/routing_constants.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import '../global/global_constants.dart';
import '../models/notice_intro.dart';
import 'package:flutter/material.dart';

import '../shared/app_theme.dart';
import '../bloc/notice_content_bloc.dart';
import '../global/global_functions.dart';
import '../styles/notice_detail_consts.dart';

enum _ShortlistAction { profiles, counts, cgpa }

// ignore: must_be_immutable
class NoticeDetail extends StatefulWidget {
  final NoticeIntro? noticeIntro;
  List<NoticeIntro?>? listOfNotices;
  ListNoticesBloc listNoticesBloc;
  NoticeDetail(
      {required this.noticeIntro,
      required this.listOfNotices,
      required this.listNoticesBloc});

  @override
  _NoticeDetailState createState() => _NoticeDetailState();
}

class _NoticeDetailState extends State<NoticeDetail> {
  NoticeContentBloc _noticeContentBloc = NoticeContentBloc();
  PlatformWebViewController _webViewController = PlatformWebViewController(
      const PlatformWebViewControllerCreationParams());
  NoticeDetailBloc _noticeDetailBloc = NoticeDetailBloc();
  bool pdfAlreadyOpened = false;
  bool snackBarShown = false;
  late StreamSubscription _streamSubscription;
  int currentIndex = 0;
  String? _noticeHtml;
  ShortlistProfiles? _profiles;
  bool _showProfiles = false;
  bool _showCgpa = false;
  String? _renderedHtml;
  bool? _renderedDark;
  Timer? _profileRefresh;
  final _searchController = TextEditingController();
  bool _searchOpen = false;

  ShortlistProfiles _loadProfiles({bool loadAcademicDetails = true}) {
    final existing = _profiles;
    if (existing != null) {
      if (loadAcademicDetails) unawaited(existing.loadAcademicDetails());
      return existing;
    }
    final profiles = ShortlistProfiles(_noticeHtml!);
    _profiles = profiles;
    profiles.addListener(() {
      if ((!_showProfiles && !_showCgpa) || _profileRefresh?.isActive == true)
        return;
      _profileRefresh = Timer(const Duration(seconds: 1), () {
        if (mounted && _profiles == profiles && (_showProfiles || _showCgpa)) {
          setState(() {});
        }
      });
    });
    if (profiles.hasLinks && loadAcademicDetails) {
      unawaited(profiles.loadAcademicDetails());
    }
    return profiles;
  }

  void _toggleProfiles() {
    if (_showProfiles) {
      setState(() => _showProfiles = false);
      return;
    }
    if (_noticeHtml == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Notice content is still loading. Please try again.'),
      ));
      return;
    }
    final profiles = _loadProfiles(loadAcademicDetails: false);
    if (!profiles.hasLinks) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No eight-digit enrollment candidates found.'),
      ));
      return;
    }
    setState(() {
      _showProfiles = true;
    });
    unawaited(profiles.loadAcademicDetails());
  }

  Future<void> _toggleCgpa() async {
    if (_showCgpa) {
      setState(() => _showCgpa = false);
      return;
    }
    if (_noticeHtml == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Notice content is still loading. Please try again.'),
      ));
      return;
    }
    if (!_loadProfiles(loadAcademicDetails: false).hasLinks) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No eight-digit enrollment candidates found.'),
      ));
      return;
    }
    setState(() {
      _showCgpa = true;
    });
    await _profiles!.loadCgpaDetails();
  }

  void _showCgpaHistory(String enrollment) {
    final history = _profiles?.cgpaHistory(enrollment);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('CGPA history · $enrollment'),
        content: SizedBox(
          width: double.maxFinite,
          child: history == null || history.entries.isEmpty
              ? const Center(child: Text('CGPA/SGPA history unavailable'))
              : ListView(
                  shrinkWrap: true,
                  children: history.entries.reversed
                      .map((entry) => ListTile(
                            dense: true,
                            title: Text('Semester ${entry.semester}'),
                            subtitle: Text(
                              'CGPA: ${entry.cgpa?.toStringAsFixed(2) ?? 'Unavailable'}  |  '
                              'SGPA: ${entry.sgpa?.toStringAsFixed(2) ?? 'Unavailable'}',
                            ),
                          ))
                      .toList(),
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ],
      ),
    );
  }

  void _showCounts() {
    if (_noticeHtml == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Notice content is still loading. Please try again.'),
      ));
      return;
    }
    final profiles = _loadProfiles();
    if (!profiles.hasLinks) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No eight-digit enrollment candidates found.'),
      ));
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => ShortlistCounts(profiles: profiles),
    );
  }

  PopupMenuItem<_ShortlistAction> _shortlistMenuItem({
    required _ShortlistAction action,
    required IconData icon,
    required String title,
    required String subtitle,
    bool selected = false,
  }) =>
      PopupMenuItem<_ShortlistAction>(
        value: action,
        height: 64,
        child: SizedBox(
          width: 250,
          child: Row(
            children: [
              Icon(icon, color: context.colors.primary, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                Icon(Icons.check, size: 19, color: context.colors.primary),
              ],
            ],
          ),
        ),
      );

  Future<void> _applyNoticeSearch(String query) async {
    if (_noticeHtml == null) return;
    try {
      final encodedQuery = jsonEncode(query.trim());
      const script = r"""
(function(query) {
  var body = document.body;
  if (!body) return;
  var oldMarks = body.querySelectorAll('mark.notice-find-highlight');
  for (var i = oldMarks.length - 1; i >= 0; i--) {
    var oldMark = oldMarks[i];
    oldMark.parentNode.replaceChild(document.createTextNode(oldMark.textContent || ''), oldMark);
  }
  body.normalize();
  window.__noticeFindMatches = [];
  window.__noticeFindIndex = -1;
  window.__noticeFindStep = function(delta) {
    var matches = window.__noticeFindMatches || [];
    if (!matches.length) return;
    var next = window.__noticeFindIndex + delta;
    window.__noticeFindIndex = (next % matches.length + matches.length) % matches.length;
    for (var j = 0; j < matches.length; j++) {
      matches[j].style.backgroundColor = j === window.__noticeFindIndex ? '#ff9800' : '#ffeb3b';
      matches[j].style.color = '#111111';
      matches[j].style.outline = j === window.__noticeFindIndex ? '2px solid #e65100' : 'none';
    }
    matches[window.__noticeFindIndex].scrollIntoView({block: 'center', behavior: 'smooth'});
  };
  if (!query) return;
  var walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, {
    acceptNode: function(node) {
      var parent = node.parentElement;
      if (!node.nodeValue || !node.nodeValue.trim() || !parent) return NodeFilter.FILTER_REJECT;
      if (parent.closest('script, style, mark, noscript')) return NodeFilter.FILTER_REJECT;
      return NodeFilter.FILTER_ACCEPT;
    }
  });
  var nodes = [];
  while (walker.nextNode()) nodes.push(walker.currentNode);
  var needle = query.toLocaleLowerCase();
  for (var n = 0; n < nodes.length; n++) {
    var node = nodes[n];
    var original = node.nodeValue;
    var lower = original.toLocaleLowerCase();
    var offset = 0;
    var found = lower.indexOf(needle, offset);
    if (found < 0) continue;
    var fragment = document.createDocumentFragment();
    while (found >= 0) {
      if (found > offset) fragment.appendChild(document.createTextNode(original.slice(offset, found)));
      var mark = document.createElement('mark');
      mark.className = 'notice-find-highlight';
      mark.style.backgroundColor = '#ffeb3b';
      mark.style.color = '#111111';
      mark.textContent = original.slice(found, found + query.length);
      fragment.appendChild(mark);
      window.__noticeFindMatches.push(mark);
      offset = found + query.length;
      found = lower.indexOf(needle, offset);
    }
    if (offset < original.length) fragment.appendChild(document.createTextNode(original.slice(offset)));
    node.parentNode.replaceChild(fragment, node);
  }
  if (window.__noticeFindMatches.length) window.__noticeFindStep(1);
})(QUERY);
""";
      await _webViewController
          .runJavaScript(script.replaceFirst('QUERY', encodedQuery));
    } catch (_) {}
  }

  Future<void> _moveNoticeSearch(int direction) async {
    try {
      await _webViewController.runJavaScript(
          'window.__noticeFindStep && window.__noticeFindStep($direction);');
    } catch (_) {}
  }

  void _openNoticeSearch() {
    setState(() => _searchOpen = true);
  }

  void _closeNoticeSearch() {
    _searchController.clear();
    setState(() => _searchOpen = false);
    unawaited(_applyNoticeSearch(''));
  }

  Future<void> _restoreNoticeSearch() async {
    if (mounted && _searchOpen && _searchController.text.trim().isNotEmpty) {
      await _applyNoticeSearch(_searchController.text);
    }
  }

  @override
  void initState() {
    _noticeContentBloc.context = context;
    _noticeContentBloc.noticeIntro = widget.noticeIntro;
    _noticeContentBloc.starred = widget.noticeIntro!.starred;
    _noticeContentBloc.eventSink.add(NoticeContentEvents.fetchContent);
    _streamSubscription = _noticeDetailBloc.eventStream.listen((event) {
      if (event == CurrentWidget.noticeDetail) {
        _noticeContentBloc.eventSink.add(NoticeContentEvents.fetchContent);
        _webViewController.reload();
      }
    });
    super.initState();
  }

  @override
  void dispose() {
    _profileRefresh?.cancel();
    _profiles?.dispose();
    _searchController.dispose();
    _noticeContentBloc.disposeStreams();
    // Canceling the stream subscription so it does not leaves a dangling listener to the stream preventing race condition
    _streamSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    double _width = MediaQuery.of(context).size.width;
    double _height = MediaQuery.of(context).size.height;
    return Scaffold(
      appBar: AppBar(
        elevation: 0.0,
        leadingWidth: 30.0,
        leading: IconButton(
          icon: screenPopIcon(context.appBarForeground),
          onPressed: () {
            if (previousRoute == launchingRoute) {
              navigatorKey.currentState!
                  .pushReplacementNamed(bottomNavigationRoute);
            } else {
              navigatorKey.currentState!.pop();
            }
          },
        ),
        backgroundColor: context.appBarSurface,
        foregroundColor: context.appBarForeground,
        centerTitle: false,
        actions: _searchOpen
            ? [
                IconButton(
                  tooltip: 'Previous match',
                  icon: const Icon(Icons.keyboard_arrow_up),
                  onPressed: () => _moveNoticeSearch(-1),
                ),
                IconButton(
                  tooltip: 'Next match',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: () => _moveNoticeSearch(1),
                ),
                IconButton(
                  tooltip: 'Close search',
                  icon: const Icon(Icons.close),
                  onPressed: _closeNoticeSearch,
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Find in notice',
                  icon: const Icon(Icons.search),
                  onPressed: _openNoticeSearch,
                ),
                PopupMenuButton<_ShortlistAction>(
                  tooltip: 'Student information',
                  position: PopupMenuPosition.under,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  onSelected: (action) {
                    switch (action) {
                      case _ShortlistAction.profiles:
                        _toggleProfiles();
                        break;
                      case _ShortlistAction.counts:
                        _showCounts();
                        break;
                      case _ShortlistAction.cgpa:
                        unawaited(_toggleCgpa());
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    _shortlistMenuItem(
                      action: _ShortlistAction.profiles,
                      icon: _showProfiles ? Icons.link : Icons.person_search,
                      title: 'Student profiles',
                      subtitle: _showProfiles
                          ? 'Hide branch, year and semester details'
                          : 'Show branch, year and semester details',
                      selected: _showProfiles,
                    ),
                    _shortlistMenuItem(
                      action: _ShortlistAction.counts,
                      icon: Icons.table_chart_outlined,
                      title: 'Show counts',
                      subtitle: 'View detected entries by branch and room',
                    ),
                    _shortlistMenuItem(
                      action: _ShortlistAction.cgpa,
                      icon: Icons.school_outlined,
                      title: _showCgpa ? 'Hide CGPA' : 'Show CGPA',
                      subtitle: _showCgpa
                          ? 'Hide CGPA values and semester history'
                          : 'Link enrollment numbers and show CGPA history',
                      selected: _showCgpa,
                    ),
                  ],
                ),
              ],
        title: _searchOpen
            ? TextField(
                controller: _searchController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _applyNoticeSearch,
                onSubmitted: (_) => _moveNoticeSearch(1),
                style: TextStyle(color: context.colors.onSurface, fontSize: 18),
                cursorColor: context.colors.primary,
                decoration: InputDecoration(
                  hintText: 'Find in notice',
                  hintStyle: TextStyle(color: context.mutedText),
                  border: InputBorder.none,
                  isDense: true,
                ),
              )
            : Text(
                widget.noticeIntro!.department!,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 18.0, fontWeight: FontWeight.w700),
              ),
      ),
      body: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) {
            return;
          }
          if (previousRoute == launchingRoute) {
            navigatorKey.currentState!
                .pushReplacementNamed(bottomNavigationRoute);
          } else {
            navigatorKey.currentState!.pop();
          }
        },
        child: Container(
          width: _width,
          height: _height * 0.88,
          child: Column(
            children: [
              buildNoticeIntro(_width),
              buildNoticeContent(_width),
            ],
          ),
        ),
      ),
    );
  }

  Expanded buildNoticeContent(double width) {
    return Expanded(
      child: Container(
        color: context.pageSurface,
        width: width,
        child: Center(
          child: StreamBuilder(
            stream: _noticeContentBloc.contentStream,
            builder: (context, snapshot) {
              if (snapshot.hasData) {
                return buildContent(snapshot, dark: context.isDark);
              } else if (snapshot.hasError) {
                return buildErrorWidget(snapshot);
              }
              return buildLoadingWidget();
            },
          ),
        ),
      ),
    );
  }

  Future<void> _refreshNoticeFormatting() async {
    if (!mounted) return;
    // Read the authored backgrounds before changing any foreground colors.
    const script = r'''
(() => {
  if (!document.body) return;
  const dark = getComputedStyle(document.documentElement).colorScheme === 'dark';
  const fills = new WeakMap();
  const changes = [];
  const base = dark ? [22, 25, 30] : [255, 255, 255];
  for (const element of document.body.querySelectorAll('*')) {
    if (element.classList.contains('notice-find-highlight')) continue;
    const inherited = fills.get(element.parentElement);
    const style = getComputedStyle(element);
    const rgb = /^rgba?[(]([^)]+)[)]$/.exec(style.backgroundColor);
    let fill = inherited;
    if (rgb) {
      const channels = rgb[1].split(',').map(Number);
      const alpha = channels[3] ?? 1;
      if (alpha > 0 && channels.every(Number.isFinite)) {
        const under = inherited ?? base;
        fill = under.map((value, i) => channels[i] * alpha + value * (1 - alpha));
      }
    }
    if (!fill) continue;
    fills.set(element, fill);
    if (element.matches('img, svg, svg *, video, canvas')) continue;
    const linear = fill.map(value => {
      const srgb = value / 255;
      return srgb <= 0.04045 ? srgb / 12.92 : ((srgb + 0.055) / 1.055) ** 2.4;
    });
    const luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2];
    changes.push([element, luminance >= 0.179 ? '#000000' : '#ffffff']);
  }
  for (const [element, color] of changes) {
    element.style.setProperty('color', color, 'important');
  }
})();
''';
    try {
      await _webViewController.runJavaScript(script);
    } catch (_) {
      // A document may be replaced while the WebView is updating.
    }
    await _restoreNoticeSearch();
  }

  String wrapHtmlHeaders(String originalHtml, {required bool dark}) {
    final pageBackground = dark ? '#121821' : '#ffffff';
    final pageText = dark ? '#f1f4f8' : '#202832';
    final linkColor = dark ? '#9bc3ff' : '#245da8';
    final themeStyles = '''
      html { color-scheme: ${dark ? 'dark' : 'light'}; background: $pageBackground; color: $pageText; }
      body { background: $pageBackground; color: $pageText; }
      a { color: $linkColor; }
    ''';
    return """
      <!DOCTYPE html>
      <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1.0, minimum-scale=1.0, maximum-scale=5.0, user-scalable=yes">
          <style>
            $themeStyles
            body {
              font-family: sans-serif;
              font-size: 0.65em;
            }
            img {
              height: auto;
              max-width: 100%;
            }
          </style>
        </head>
        <body>
          $originalHtml
        </body>
      </html>
    """;
  }

  Container buildContent(AsyncSnapshot snapshot, {required bool dark}) {
    final source = snapshot.data.content as String? ?? '';
    if (_noticeHtml != source) {
      _noticeHtml = source;
      // The content stream rebuilds only the body. Refresh the parent after
      // this frame so the app bar also sees the newly loaded shortlist.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      _profileRefresh?.cancel();
      _profiles?.dispose();
      _profiles = null;
      _renderedHtml = null;
      _showProfiles = false;
      _showCgpa = false;
    }
    final content = _showCgpa && _showProfiles
        ? _profiles?.markupWithCgpa ?? source
        : _showCgpa
            ? _profiles?.cgpaMarkup ?? source
            : _showProfiles
                ? _profiles?.markup ?? source
                : source;
    if (_renderedHtml == content && _renderedDark == dark) {
      return Container(child: webviewFromCreationParams(_webViewController));
    }
    final modifiedHtml = wrapHtmlHeaders(content, dark: dark);
    final firstLoad = _renderedHtml == null;
    final themeChanged = _renderedDark != dark;
    _renderedHtml = content;
    _renderedDark = dark;
    if (!firstLoad && !themeChanged && (_showProfiles || _showCgpa)) {
      // Replace the body in place so a progressing lookup preserves the scroll.
      // If the initial document is still loading, reload the full notice.
      unawaited(_updateWebView(content, modifiedHtml, dark: dark));
      return Container(child: webviewFromCreationParams(_webViewController));
    }
    final delegate = PlatformNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    delegate.setOnPageFinished((_) => unawaited(_refreshNoticeFormatting()));
    delegate.setOnNavigationRequest((navigation) async {
      final url = navigation.url;
      final parsed = Uri.tryParse(url);
      if (parsed?.scheme == 'noticeboardv2' && parsed?.host == 'cgpa-history') {
        final enrollment = parsed?.pathSegments.isNotEmpty == true
            ? parsed!.pathSegments.first
            : '';
        if (RegExp(r'^\d{8}$').hasMatch(enrollment)) {
          _showCgpaHistory(enrollment);
        }
        return NavigationDecision.prevent;
      }
      if (url.endsWith(".pdf") && !pdfAlreadyOpened) {
        pdfAlreadyOpened = true;
        if (await canLaunchUrlString(url)) {
          final newUrl = "https://docs.google.com/gview?embedded=true&url=$url";
          await launchUrlString(newUrl);
        }
        return NavigationDecision.prevent;
      } else {
        if (await canLaunchUrlString(url)) {
          await launchUrlString(
            url,
            mode: LaunchMode.externalApplication,
          );
          return NavigationDecision.prevent;
        }
      }
      return NavigationDecision.navigate;
    });
    _webViewController
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setPlatformNavigationDelegate(delegate)
      ..enableZoom(true)
      ..loadHtmlString(modifiedHtml);

    return Container(child: webviewFromCreationParams(_webViewController));
  }

  Future<void> _updateWebView(String content, String fullHtml,
      {required bool dark}) async {
    try {
      await _webViewController.runJavaScript(
        'document.body.innerHTML = ${jsonEncode(content)};',
      );
      await _refreshNoticeFormatting();
    } catch (_) {
      if (mounted && _renderedHtml == content && _renderedDark == dark) {
        await _webViewController.loadHtmlString(fullHtml);
      }
    }
  }

  Container buildNoticeIntro(double _width) {
    return Container(
      color: context.noticeTint,
      width: _width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 20.0),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.noticeIntro!.title!,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                )
              ],
            ),
            sizedBox(5.0),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.noticeIntro!.dateCreated!),
                Row(
                  children: [
                    StreamBuilder<bool?>(
                      stream: _noticeContentBloc.starStream,
                      initialData: widget.noticeIntro!.starred,
                      builder: (context, snapshot) {
                        return GestureDetector(
                            onTap: () {
                              widget.listNoticesBloc.toggleBookMarkSink
                                  .add(widget.noticeIntro!);
                              _noticeContentBloc.eventSink
                                  .add(NoticeContentEvents.toggleStar);
                            },
                            child: bookMarkIconDecider(snapshot.data!));
                      },
                    ),
                    SizedBox(
                      width: 10.0,
                    ),
                    GestureDetector(
                      onTap: () {
                        _noticeContentBloc.eventSink
                            .add(NoticeContentEvents.shareNotice);
                      },
                      child: shareIcon,
                    )
                  ],
                )
              ],
            )
          ],
        ),
      ),
    );
  }
}
