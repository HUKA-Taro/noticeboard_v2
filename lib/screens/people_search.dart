import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/cgpa_lookup_service.dart';
import '../services/people_search_service.dart';
import '../shared/app_theme.dart';
import 'notification_history.dart';

class PeopleSearchScreen extends StatefulWidget {
  const PeopleSearchScreen({super.key});

  @override
  State<PeopleSearchScreen> createState() => _PeopleSearchScreenState();
}

class _PeopleSearchScreenState extends State<PeopleSearchScreen> {
  final _controller = TextEditingController();
  final _search = PeopleSearchService();
  List<Map<String, dynamic>> _results = const [];
  final Set<String> _seen = {};
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  String? _loadMoreError;
  String _query = '';
  int _currentPage = 1;
  int _request = 0;

  @override
  void dispose() {
    _controller.dispose();
    _search.close();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    final request = ++_request;
    setState(() {
      _query = query;
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _error = null;
      _loadMoreError = null;
      _currentPage = 1;
      _results = const [];
      _seen.clear();
    });
    try {
      final page = await _search.search(query);
      if (!mounted || request != _request) return;
      setState(() {
        _results = _uniqueResults(page.results, page: page.currentPage);
        _currentPage = page.currentPage;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = _searchError(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_hasMore || _query.isEmpty) return;
    final request = _request;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await _search.search(_query, page: _currentPage + 1);
      if (!mounted || request != _request) return;
      setState(() {
        _results = [
          ..._results,
          ..._uniqueResults(page.results, page: page.currentPage),
        ];
        _currentPage = page.currentPage;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _loadMoreError = _searchError(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loadingMore = false);
    }
  }

  List<Map<String, dynamic>> _uniqueResults(List<Map<String, dynamic>> people,
      {required int page}) {
    final unique = <Map<String, dynamic>>[];
    for (var index = 0; index < people.length; index++) {
      final person = people[index];
      final enrollment = _enrollment(person);
      final name = _text(person['fullName']) ?? 'Student';
      final key = enrollment.isNotEmpty
          ? enrollment
          : '$name|${_text(person['branchName']) ?? ''}|$page|$index';
      if (_seen.add(key)) unique.add(person);
    }
    return unique;
  }

  String _searchError(Object error) => error is PeopleSearchException
      ? error.message
      : 'Could not load People Search. Try again.';

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.pageSurface,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('People Search'),
          backgroundColor: context.appBarSurface,
          foregroundColor: context.appBarForeground,
          elevation: 0,
          actions: [
            IconButton(
              tooltip: 'Notification history',
              icon: const Icon(Icons.notifications_none),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const NotificationHistoryScreen(),
              )),
            ),
          ],
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _runSearch(),
              decoration: InputDecoration(
                hintText: 'Search by name or enrollment number',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _runSearch),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null && _results.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
              ),
            )
          else if (_results.isEmpty)
            Expanded(
              child: Center(
                child: Text(_loading
                    ? 'Searching…'
                    : 'Search for a student by name or enrollment number.'),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: _results.length +
                    (_hasMore || _loadMoreError != null ? 1 : 0),
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 76),
                itemBuilder: (context, index) {
                  if (index == _results.length) return _loadMoreTile();
                  return _personTile(context, _results[index]);
                },
              ),
            ),
        ]),
      );

  Widget _personTile(BuildContext context, Map<String, dynamic> person) {
    final enrollment = _enrollment(person);
    final branch = _text(person['branchName'] ?? person['branch']);
    final year = _text(person['currentYear']);
    final details = [
      if (enrollment.isNotEmpty) enrollment,
      if (branch != null) branch,
      if (year != null) 'Year $year',
    ].join(' · ');
    final name = _text(person['fullName']) ?? 'Student';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: _personAvatar(context, person['displayPicture'], name, 48),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details.isEmpty ? 'Student profile' : details,
          maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: RegExp(r'^\d{8}$').hasMatch(enrollment)
          ? () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PeopleProfileDetailScreen(
                  enrollment: enrollment,
                  searchResult: person,
                ),
              ))
          : null,
    );
  }

  Widget _loadMoreTile() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return ListTile(
      title: Text(_loadMoreError ?? 'Load more results'),
      trailing: const Icon(Icons.expand_more),
      onTap: _loadMore,
    );
  }
}

class PeopleProfileDetailScreen extends StatefulWidget {
  const PeopleProfileDetailScreen({
    super.key,
    required this.enrollment,
    required this.searchResult,
  });

  final String enrollment;
  final Map<String, dynamic> searchResult;

  @override
  State<PeopleProfileDetailScreen> createState() =>
      _PeopleProfileDetailScreenState();
}

class _PeopleProfileDetailScreenState extends State<PeopleProfileDetailScreen> {
  static const _profileGroups = <_ProfileGroup>[
    _ProfileGroup('about', 'About', Icons.person_outline, const []),
    _ProfileGroup('achievements', 'Achievements', Icons.emoji_events_outlined,
        ['achievement']),
    _ProfileGroup('education', 'Education', Icons.school_outlined,
        ['previous_education']),
    _ProfileGroup('experience', 'Experience', Icons.work_outline,
        ['experience', 'position']),
    _ProfileGroup('projects', 'Projects', Icons.folder_outlined,
        ['project', 'book', 'paper']),
    _ProfileGroup(
        'references', 'References', Icons.person_pin_outlined, ['referee']),
    _ProfileGroup(
        'more', 'More', Icons.more_horiz, ['interest', 'skill', 'social_link']),
  ];

  static const _sectionTitles = <String, String>{
    'achievement': 'Achievements',
    'previous_education': 'Previous Education',
    'experience': 'Work Experiences',
    'position': 'Positions',
    'project': 'Projects',
    'book': 'Books',
    'paper': 'Papers',
    'referee': 'References',
    'interest': 'Interests',
    'skill': 'Skills',
    'social_link': 'Social Links',
  };

  final _service = PeopleSearchService();
  final _cgpaLookup = CgpaLookupService();
  Map<String, dynamic>? _profile;
  Map<String, List<Map<String, dynamic>>> _profileSections = const {};
  Set<String> _failedProfileSections = const {};
  CgpaHistory? _history;
  bool _loading = true;
  bool _cgpaLoading = false;
  bool _profileSectionsLoading = false;
  int _profileSectionsRequest = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _service.fetchProfile(widget.enrollment);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _loading = false;
        _cgpaLoading = true;
      });
      unawaited(_loadProfileSections());

      // Resolve the dedicated visible/verified academic API before considering
      // the current CGPA value returned by the People profile.
      final history = await _cgpaLookup.lookup(widget.enrollment);
      if (mounted) {
        setState(() {
          _history = history;
          _cgpaLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is PeopleSearchException
              ? error.message
              : 'Could not load this student profile. Try again.';
          _loading = false;
          _cgpaLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile ?? const <String, dynamic>{};
    final name =
        _text(profile['fullName'] ?? widget.searchResult['fullName']) ??
            'Student';
    final branch = _text(profile['branch'] ??
        profile['branchName'] ??
        widget.searchResult['branchName']);
    final year =
        _text(profile['currentYear'] ?? widget.searchResult['currentYear']);
    final semester = _text(profile['degreeSem'] ?? profile['currentSemester']);

    return Scaffold(
      backgroundColor: context.pageSurface,
      appBar: AppBar(
        title: const Text('Student profile'),
        backgroundColor: context.appBarSurface,
        foregroundColor: context.appBarForeground,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _profile == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    if (_profileSectionsLoading)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    _profileSummaryCard(
                      context,
                      profile,
                      name: name,
                      branch: branch,
                      year: year,
                      semester: semester,
                    ),
                    ..._profileGroupCards(context, profile),
                    if (_profileSectionsLoading && _profileSections.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    if (!_profileSectionsLoading &&
                        _failedProfileSections.isNotEmpty)
                      _profileSectionsUnavailableCard(),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_error!,
                            style: TextStyle(color: context.mutedText)),
                      ),
                  ],
                ),
    );
  }

  Future<void> _loadProfileSections() async {
    final request = ++_profileSectionsRequest;
    if (mounted) {
      setState(() => _profileSectionsLoading = true);
    }
    try {
      final result = await _service.fetchProfileSections(widget.enrollment);
      if (!mounted || request != _profileSectionsRequest) return;
      setState(() {
        _profileSections = result.sections;
        _failedProfileSections = result.failedSections;
      });
    } catch (_) {
      if (!mounted || request != _profileSectionsRequest) return;
      setState(() => _failedProfileSections = const {'profile_sections'});
    } finally {
      if (mounted && request == _profileSectionsRequest) {
        setState(() => _profileSectionsLoading = false);
      }
    }
  }

  Widget _profileSummaryCard(
    BuildContext context,
    Map<String, dynamic> profile, {
    required String name,
    required String? branch,
    required String? year,
    required String? semester,
  }) {
    final email = _text(profile['emailAddress']);
    final image =
        profile['displayPicture'] ?? widget.searchResult['displayPicture'];
    final imageUrl = _imageUrl(image);
    final academicLine = [
      if (branch != null) branch,
      if (year != null) 'Year $year',
    ].join('  ·  ');

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: imageUrl != null,
              label: imageUrl == null ? null : 'View profile photo',
              child: GestureDetector(
                onTap: imageUrl == null
                    ? null
                    : () => _openPhotoViewer(context, imageUrl),
                child: Hero(
                  tag: imageUrl ?? 'profile-${widget.enrollment}',
                  child: _personAvatar(context, image, name, 80),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text('@${widget.enrollment}',
                      style: TextStyle(color: context.mutedText)),
                  if (academicLine.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Text(academicLine,
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                  if (semester != null) ...[
                    const SizedBox(height: 3),
                    Text(semester, style: TextStyle(color: context.mutedText)),
                  ],
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Open Channel i profile',
                  onPressed: _openChanneliProfile,
                  icon: const Icon(Icons.open_in_new),
                  visualDensity: VisualDensity.compact,
                ),
                if (email != null)
                  IconButton(
                    tooltip: 'Email',
                    onPressed: () => _openLink('mailto:$email'),
                    icon: const Icon(Icons.mail_outline),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<_ProfileGroup> _availableGroups(Map<String, dynamic> profile) {
    if (_profileSectionsLoading && _profileSections.isEmpty) return const [];
    return _profileGroups.where((group) {
      if (group.id == 'about') {
        return _text(profile['description']) != null ||
            _websiteLinks(profile).isNotEmpty;
      }
      if (group.id == 'education' && _shouldShowCgpa(profile)) return true;
      return group.routes
          .any((route) => (_profileSections[route] ?? const []).isNotEmpty);
    }).toList();
  }

  bool _shouldShowCgpa(Map<String, dynamic> profile) =>
      _cgpaLoading ||
      _showCgpa(profile) ||
      (_history?.entries
              .any((entry) => entry.cgpa != null || entry.sgpa != null) ??
          false);

  List<Widget> _profileGroupCards(
      BuildContext context, Map<String, dynamic> profile) {
    final groups = _availableGroups(profile);
    return groups
        .map((group) => _profileGroupCard(context, profile, group))
        .toList();
  }

  Widget _profileGroupCard(
      BuildContext context, Map<String, dynamic> profile, _ProfileGroup group) {
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(group.icon, color: context.colors.primary, size: 21),
              const SizedBox(width: 9),
              Expanded(
                child: Text(group.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
              ),
            ]),
            if (group.id == 'about') ...[
              if (_text(profile['description']) case final description?) ...[
                const SizedBox(height: 12),
                _longDescription(description),
              ],
              ..._websiteLinks(profile),
            ],
            if (group.id == 'education' && _shouldShowCgpa(profile)) ...[
              const SizedBox(height: 6),
              _cgpaSection(profile),
            ],
            for (final route in group.routes)
              if ((_profileSections[route] ?? const []).isNotEmpty) ...[
                if (group.routes.length > 1 || group.id == 'education')
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 2),
                    child: Text(
                      _sectionTitles[route] ?? _fieldLabel(route),
                      style: TextStyle(
                        color: context.mutedText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                for (final row in _profileSections[route]!)
                  _profileRecordCard(context, route, row),
              ],
          ],
        ),
      ),
    );
  }

  Widget _profileRecordCard(
      BuildContext context, String route, Map<String, dynamic> row) {
    final title = _recordTitle(route, row);
    final subtitle = _recordSubtitle(route, row);
    final dates = _recordDates(row);
    final description = _text(row['description']);
    final images = <String>[];
    if (route == 'project') {
      for (final entry in row.entries) {
        if (_isImageField(entry.key)) {
          images.addAll(_imageUrls(entry.value, imageContext: true));
        }
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.isDark ? context.pageSurface : const Color(0xFFF8FAFD),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Text(title,
                style: route == 'achievement'
                    ? Theme.of(context).textTheme.bodyLarge
                    : Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        )),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(subtitle, style: TextStyle(color: context.mutedText)),
          ],
          if (dates != null) ...[
            const SizedBox(height: 4),
            Text(dates,
                style: TextStyle(color: context.mutedText, fontSize: 12)),
          ],
          if (description != null) ...[
            const SizedBox(height: 6),
            _longDescription(description),
          ],
          for (final detail in _recordDetails(route, row))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _recordDetailLine(context, detail.key, detail.value),
            ),
          if (images.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final imageUrl in images)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    imageUrl,
                    width: double.infinity,
                    height: 190,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String? _recordTitle(String route, Map<String, dynamic> row) {
    switch (route) {
      case 'achievement':
        return _text(row['achievement']);
      case 'interest':
        return _text(row['interest'] ?? row['title'] ?? row['name']);
      case 'previous_education':
        final degree = _text(row['degree']);
        final field = _text(row['graduationDisplay'] ?? row['field']);
        return degree == null
            ? field
            : field == null || field == degree
                ? degree
                : '$degree ($field)';
      case 'experience':
        return _text(row['position']) ??
            _experienceTypeLabel(row['experienceType']);
      case 'position':
        return _text(row['position']);
      case 'project':
        return _text(row['topic'] ?? row['field']);
      case 'book':
      case 'paper':
        return _text(
            row['title'] ?? row['name'] ?? row['paper'] ?? row['book']);
      case 'referee':
        return _text(row['referee'] ?? row['name']);
      case 'social_link':
        return _text(row['name'] ?? row['title'] ?? row['platform']);
      default:
        return null;
    }
  }

  String? _recordSubtitle(String route, Map<String, dynamic> row) {
    switch (route) {
      case 'previous_education':
        return _text(row['institute']);
      case 'referee':
        final designation = _text(row['designation']);
        final institute = _text(row['institute']);
        final parts = [
          if (designation != null) designation,
          if (institute != null) institute,
        ];
        return parts.isEmpty ? null : parts.join('  |  ');
      case 'experience':
      case 'position':
        final organisation = _text(row['organisation']);
        final type = route == 'experience'
            ? (_text(row['position']) == null
                ? null
                : _experienceTypeLabel(row['experienceType']))
            : null;
        final parts = [
          if (type != null) type,
          if (organisation != null) organisation,
        ];
        return parts.isEmpty ? null : parts.join('  |  ');
      case 'project':
        return _text(row['field']);
      case 'book':
      case 'paper':
        return _text(row['authors'] ?? row['publisher'] ?? row['journal']);
      case 'social_link':
        final platform = _text(row['platform']);
        return platform == _recordTitle(route, row) ? null : platform;
      default:
        return null;
    }
  }

  String? _experienceTypeLabel(dynamic value) {
    switch (value?.toString().trim().toLowerCase()) {
      case 'int':
        return 'Internship';
      case 'job':
        return 'Job';
      default:
        return null;
    }
  }

  String? _recordDates(Map<String, dynamic> row) {
    final start = _dateLabel(row['startDate']);
    final end = _dateLabel(row['endDate']);
    if (start != null && end != null) return '$start to $end';
    if (start != null) return start;
    if (end != null) return end;
    return _text(row['year']);
  }

  String? _dateLabel(dynamic value) {
    final raw = _text(value);
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[parsed.month - 1]} ${parsed.year}';
  }

  List<MapEntry<String, String>> _recordDetails(
      String route, Map<String, dynamic> row) {
    final fields = switch (route) {
      'previous_education' => const <String, String>{
          'field': 'Field',
          'percentage': 'Percentage',
          'cgpa': 'CGPA',
        },
      'referee' => const <String, String>{
          'email': 'Email',
          'phone': 'Phone',
        },
      'skill' => const <String, String>{
          'computerLanguages': 'Programming languages',
          'softwarePackages': 'Software',
          'languages': 'Languages',
          'additionalCourses': 'Additional courses',
          'minorCourses': 'Minor courses',
        },
      'book' || 'paper' => const <String, String>{
          'journal': 'Journal',
          'publisher': 'Publisher',
          'publication': 'Publication',
        },
      'social_link' => const <String, String>{
          'url': 'Link',
          'link': 'Link',
          'website': 'Link',
        },
      _ => const <String, String>{},
    };

    final output = <MapEntry<String, String>>[];
    final seen = <String>{};
    for (final entry in fields.entries) {
      final value = _displayProfileValue(row[entry.key]);
      if (value == null || !seen.add(value)) continue;
      if (route == 'previous_education' &&
          entry.key == 'field' &&
          (_recordTitle(route, row)?.contains(value) ?? false)) {
        continue;
      }
      final display = entry.key == 'percentage' && !value.trim().endsWith('%')
          ? '$value%'
          : value;
      output.add(MapEntry(entry.value, display));
    }
    return output;
  }

  Widget _recordDetailLine(BuildContext context, String label, String value) {
    final uri = _webUri(value);
    if (const {'Link', 'Email', 'Phone'}.contains(label) &&
        value.trim().isNotEmpty) {
      final target = switch (label) {
        'Email' => 'mailto:$value',
        'Phone' => 'tel:$value',
        _ => uri?.toString(),
      };
      if (target == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _openLink(target),
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(label == 'Link' ? value : label,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: context.mutedText, fontSize: 12)),
        const SizedBox(height: 2),
        Text(value),
      ],
    );
  }

  Widget _longDescription(String value) {
    if (value.length <= 240) return _formattedDescription(value);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: const Text('Show full description'),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _formattedDescription(value),
        ),
      ],
    );
  }

  Widget _formattedDescription(String value) {
    final spans = <InlineSpan>[];
    final emphasis = RegExp(r'\*\*(.+?)\*\*', dotAll: true);
    var cursor = 0;
    for (final match in emphasis.allMatches(value)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: value.substring(cursor, match.start)));
      }
      spans.add(TextSpan(
        text: match.group(1),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ));
      cursor = match.end;
    }
    if (cursor < value.length) {
      spans.add(TextSpan(text: value.substring(cursor)));
    }
    return Text.rich(TextSpan(children: spans));
  }

  Widget _profileSectionsUnavailableCard() => Card(
        margin: const EdgeInsets.only(top: 8),
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('Some public profile details are unavailable.'),
          trailing: IconButton(
            tooltip: 'Retry profile details',
            icon: const Icon(Icons.refresh),
            onPressed: _loadProfileSections,
          ),
        ),
      );

  bool _isImageField(String key) {
    final normalized = key.toLowerCase();
    return normalized.contains('image') ||
        normalized.contains('picture') ||
        normalized.contains('photo');
  }

  List<String> _imageUrls(dynamic value, {required bool imageContext}) {
    final candidates = <String>[];
    void collect(dynamic item, {required bool isImage}) {
      if (item is String && isImage) {
        final uri = _projectImageUri(item);
        if (uri != null) candidates.add(uri.toString());
      } else if (item is Iterable) {
        for (final child in item) {
          collect(child, isImage: isImage);
        }
      } else if (item is Map) {
        for (final entry in item.entries) {
          final key = entry.key.toString().toLowerCase();
          final childIsImage = _isImageField(key) ||
              (isImage && const {'url', 'src', 'path', 'file'}.contains(key));
          collect(entry.value, isImage: childIsImage);
        }
      }
    }

    collect(value, isImage: imageContext);
    return candidates.toSet().toList();
  }

  Uri? _projectImageUri(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
    if (parsed != null &&
        (parsed.scheme == 'https' || parsed.scheme == 'http') &&
        parsed.host.isNotEmpty) {
      return parsed;
    }
    if (raw.startsWith('/')) return Uri.https('channeli.in', raw);
    if (RegExp(r'\.(png|jpe?g|gif|webp|svg)(\?.*)?$', caseSensitive: false)
        .hasMatch(raw)) {
      return Uri.https('channeli.in', '/$raw');
    }
    return null;
  }

  String _fieldLabel(String key) {
    final spaced = key
        .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'),
            (match) => '${match.group(1)} ${match.group(2)}')
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .trim();
    if (spaced.isEmpty) return key;
    return spaced
        .split(RegExp(r'\s+'))
        .map((part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
  }

  String? _displayProfileValue(dynamic value) {
    if (value == null) return null;
    if (value is String) return value.trim().isEmpty ? null : value.trim();
    if (value is num) return value.toString();
    if (value is bool) return null;
    if (value is Iterable) {
      final items = value
          .map(_displayProfileValue)
          .whereType<String>()
          .where((item) => item.isNotEmpty)
          .toList();
      return items.isEmpty ? null : items.join(' | ');
    }
    if (value is Map) {
      final items = <String>[];
      for (final entry in value.entries) {
        final normalized =
            entry.key.toString().toLowerCase().replaceAll('_', '');
        if (const {
          'id',
          'student',
          'priority',
          'visibility',
          'visible',
          'isvisible',
          'verified',
          'isverified',
          'studentid',
          'isfulldate',
          'ispercentage',
        }.contains(normalized)) {
          continue;
        }
        final child = _displayProfileValue(entry.value);
        if (child != null)
          items.add('${_fieldLabel(entry.key.toString())}: $child');
      }
      return items.isEmpty ? null : items.join(' | ');
    }
    return null;
  }

  Widget _cgpaSection(Map<String, dynamic> profile) {
    final usableHistory = _history?.entries
        .where((entry) => entry.cgpa != null || entry.sgpa != null)
        .toList();
    final fallback = usableHistory == null || usableHistory.isEmpty
        ? _profileCgpa(profile)
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CGPA / SGPA history',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  )),
          if (_cgpaLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (usableHistory != null && usableHistory.isNotEmpty)
            for (final entry in usableHistory.reversed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text('Semester ${entry.semester}'),
                subtitle: Text(
                    'CGPA ${_scoreLabel(entry.cgpa)}  |  SGPA ${_scoreLabel(entry.sgpa)}'),
              )
          else if (fallback != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              visualDensity: VisualDensity.compact,
              title: const Text('Current CGPA'),
              subtitle: Text(
                  '${fallback.toStringAsFixed(2)}${_text(profile['degreeSem']) == null ? '' : '  |  ${_text(profile['degreeSem'])}'}'),
            )
          else if (_showCgpa(profile))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('CGPA history is unavailable.'),
            ),
        ],
      ),
    );
  }

  double? _profileCgpa(Map<String, dynamic> profile) {
    if (!_showCgpa(profile)) return null;
    final value =
        profile['currentCgpa'] ?? profile['current_cgpa'] ?? profile['cgpa'];
    final score = double.tryParse(value?.toString() ?? '');
    return score != null && score.isFinite ? score : null;
  }

  bool _showCgpa(Map<String, dynamic> profile) {
    final value = profile['showCgpa'];
    return value == true ||
        value == 1 ||
        value?.toString().toLowerCase() == 'true';
  }

  List<Widget> _websiteLinks(Map<String, dynamic> profile) {
    const fields = <String, String>{
      'website': 'Website',
      'websiteUrl': 'Website',
      'websiteURL': 'Website',
      'website1': 'Website',
      'website2': 'Website',
      'linkedin': 'LinkedIn',
      'github': 'GitHub',
      'facebook': 'Facebook',
      'instagram': 'Instagram',
      'twitter': 'Twitter',
    };
    final chips = <Widget>[];
    final seen = <String>{};
    for (final entry in fields.entries) {
      final value = _text(profile[entry.key]);
      if (value == null) continue;
      final uri = _webUri(value);
      if (uri == null || !seen.add(uri.toString())) continue;
      chips.add(ActionChip(
        avatar: const Icon(Icons.open_in_new, size: 16),
        label: Text(entry.value),
        onPressed: () => _openLink(uri.toString()),
      ));
    }
    if (chips.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(spacing: 8, runSpacing: 4, children: chips),
      ),
    ];
  }

  Future<void> _openChanneliProfile() =>
      _openLink('https://channeli.in/student_profile/${widget.enrollment}/');

  Future<void> _openPhotoViewer(BuildContext context, String imageUrl) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _ProfilePhotoViewer(imageUrl: imageUrl),
      ));

  Future<void> _openLink(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

class _ProfileGroup {
  const _ProfileGroup(this.id, this.title, this.icon, this.routes);

  final String id;
  final String title;
  final IconData icon;
  final List<String> routes;
}

class _ProfilePhotoViewer extends StatefulWidget {
  const _ProfilePhotoViewer({required this.imageUrl});

  final String imageUrl;

  @override
  State<_ProfilePhotoViewer> createState() => _ProfilePhotoViewerState();
}

class _ProfilePhotoViewerState extends State<_ProfilePhotoViewer> {
  final _transformController = TransformationController();
  Offset? _doubleTapPosition;
  bool _zoomed = false;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_zoomed) {
      _transformController.value = Matrix4.identity();
      setState(() => _zoomed = false);
      return;
    }
    const scale = 2.4;
    final position = _doubleTapPosition ??
        Offset(MediaQuery.sizeOf(context).width / 2,
            MediaQuery.sizeOf(context).height / 2);
    _transformController.value = Matrix4.identity()
      ..translate(position.dx * (1 - scale), position.dy * (1 - scale))
      ..scale(scale);
    setState(() => _zoomed = true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            onDoubleTapDown: (details) =>
                _doubleTapPosition = details.localPosition,
            onDoubleTap: _toggleZoom,
            child: Stack(
              children: [
                Center(
                  child: InteractiveViewer(
                    transformationController: _transformController,
                    minScale: 0.8,
                    maxScale: 6,
                    child: Hero(
                      tag: widget.imageUrl,
                      child: Image.network(
                        widget.imageUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Profile photo could not be loaded.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

Widget _personAvatar(
    BuildContext context, dynamic imageValue, String name, double size) {
  final imageUrl = _imageUrl(imageValue);
  final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
  return CircleAvatar(
    radius: size / 2,
    backgroundColor: context.colors.primary.withValues(alpha: 0.14),
    child: ClipOval(
      child: imageUrl == null
          ? SizedBox.square(
              dimension: size,
              child: Center(
                child: Text(initial,
                    style: TextStyle(
                        fontSize: size * 0.38, color: context.colors.primary)),
              ),
            )
          : Image.network(
              imageUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => SizedBox.square(
                dimension: size,
                child: Center(
                  child: Text(initial,
                      style: TextStyle(
                          fontSize: size * 0.38,
                          color: context.colors.primary)),
                ),
              ),
            ),
    ),
  );
}

String? _imageUrl(dynamic value) {
  final raw = _text(value);
  if (raw == null) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null) return null;
  if (uri.hasScheme && (uri.scheme == 'https' || uri.scheme == 'http')) {
    return uri.toString();
  }
  return Uri.https('channeli.in', raw.startsWith('/') ? raw : '/$raw')
      .toString();
}

String? _text(dynamic value) {
  if (value is! String && value is! num) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String _enrollment(Map<String, dynamic> person) =>
    _text(person['enrolmentNumber'] ?? person['enrollmentNumber']) ?? '';

String _scoreLabel(double? value) => value?.toStringAsFixed(2) ?? 'Unavailable';

Uri? _webUri(String value) {
  final parsed = Uri.tryParse(value.contains('://') ? value : 'https://$value');
  if (parsed == null ||
      (parsed.scheme != 'http' && parsed.scheme != 'https') ||
      parsed.host.isEmpty) {
    return null;
  }
  return parsed;
}
