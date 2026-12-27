import 'package:material_ui/material_ui.dart';

import '../data/account_controller.dart';
import '../data/api_client.dart';
import '../models/feed_topic.dart';
import '../models/user_profile.dart';

/// Two-step first-time setup shown right after creating a new account:
/// 1. Pick topics you want to see in your feed.
/// 2. Follow up to 3 recommended creators matched to those topics.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.controller,
    this.topics,
    this.creatorLimit = 3,
  });

  final AccountController controller;
  final List<FeedTopic>? topics;
  final int creatorLimit;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final List<FeedTopic> _availableTopics;
  final Set<String> _selectedTopics = <String>{};
  final Set<String> _selectedCreators = <String>{};

  List<SuggestedCreator> _creators = const <SuggestedCreator>[];
  int _step = 0; // 0 = pick topics, 1 = suggested creators
  bool _loadingCreators = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _availableTopics = (widget.topics != null && widget.topics!.isNotEmpty)
        ? List<FeedTopic>.unmodifiable(widget.topics!)
        : TopicCatalog.defaultTopics;
  }

  List<String> get _orderedSelectedTopics => _availableTopics
      .where((FeedTopic t) => _selectedTopics.contains(t.id))
      .map((FeedTopic t) => t.id)
      .toList(growable: false);

  Future<void> _goToCreatorsStep() async {
    if (_selectedTopics.isEmpty) {
      setState(() => _error = 'Pick at least one topic to continue');
      return;
    }
    setState(() {
      _step = 1;
      _loadingCreators = true;
      _error = null;
    });
    try {
      final List<SuggestedCreator> suggested =
          await widget.controller.repository.getRecommendedCreators(
        topics: _orderedSelectedTopics,
        limit: widget.creatorLimit,
      );
      if (!mounted) return;
      final Set<String> validNames = suggested
          .map((SuggestedCreator c) => c.username)
          .toSet();
      setState(() {
        _creators = suggested;
        _selectedCreators.retainWhere(validNames.contains);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingCreators = false);
    }
  }

  Future<void> _finish({bool skipped = false}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.completeOnboarding(
        topics: skipped ? const <String>[] : _orderedSelectedTopics,
        followUsernames:
            skipped ? const <String>[] : _selectedCreators.toList(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatCount(int count) {
    if (count >= 1000) {
      final double k = count / 1000.0;
      return '${k.toStringAsFixed(k >= 10 ? 0 : 1)}K';
    }
    return '$count';
  }

  String _topicLabel(String topicId) {
    return TopicCatalog.byId(topicId)?.shortLabel ?? topicId;
  }

  @override
  Widget build(BuildContext context) {
    final bool isTopicsStep = _step == 0;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: isTopicsStep
            ? null
            : IconButton(
                key: const Key('onboarding_back'),
                tooltip: 'Back to topics',
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _step = 0;
                          _error = null;
                        }),
                icon: const Icon(Icons.arrow_back),
              ),
        title: Text(isTopicsStep ? 'Step 1 of 2' : 'Step 2 of 2'),
        actions: <Widget>[
          TextButton(
            key: const Key('onboarding_skip'),
            onPressed: _saving ? null : () => _finish(skipped: true),
            child: const Text('Skip'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  LinearProgressIndicator(
                    value: isTopicsStep ? 0.5 : 1.0,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    isTopicsStep
                        ? 'What topics do you want to see?'
                        : 'Creators to follow',
                    key: const Key('onboarding_title'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isTopicsStep
                        ? 'Choose at least one topic to personalize your feed.'
                        : 'Here are 3 creators matched to your topics.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Colors.white70),
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: isTopicsStep
                        ? _buildTopicsStep()
                        : _buildCreatorsStep(),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        key: const Key('onboarding_error'),
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                  if (isTopicsStep)
                    FilledButton(
                      key: const Key('onboarding_next'),
                      onPressed: _selectedTopics.isEmpty
                          ? null
                          : _goToCreatorsStep,
                      child: Text(
                        _selectedTopics.isEmpty
                            ? 'Select topics to continue'
                            : 'Next (${_selectedTopics.length} selected)',
                      ),
                    )
                  else
                    FilledButton(
                      key: const Key('onboarding_finish'),
                      onPressed: (_loadingCreators || _saving)
                          ? null
                          : () => _finish(),
                      child: _saving
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _selectedCreators.isEmpty
                                  ? 'Finish setup'
                                  : 'Follow ${_selectedCreators.length} & finish',
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopicsStep() {
    return ListView.separated(
      itemCount: _availableTopics.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final FeedTopic topic = _availableTopics[index];
        final bool selected = _selectedTopics.contains(topic.id);
        return InkWell(
          key: Key('onboarding_topic_${topic.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            _error = null;
            if (selected) {
              _selectedTopics.remove(topic.id);
            } else {
              _selectedTopics.add(topic.id);
            }
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0x33FF2D55)
                  : const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? const Color(0xFFFF2D55)
                    : const Color(0x26FFFFFF),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        topic.label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        topic.profile.label,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  color: selected ? const Color(0xFFFF2D55) : Colors.white38,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCreatorsStep() {
    if (_loadingCreators) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_creators.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('No creator suggestions available right now.'),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _goToCreatorsStep,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        children: <Widget>[
          for (int index = 0; index < _creators.length; index++) ...<Widget>[
            if (index > 0) const SizedBox(height: 12),
            _buildCreatorCard(_creators[index]),
          ],
        ],
      ),
    );
  }

  Widget _buildCreatorCard(SuggestedCreator creator) {
    final bool following = _selectedCreators.contains(creator.username);
    return Container(
      key: Key('onboarding_creator_${creator.username}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: following
              ? const Color(0xFFFF2D55)
              : const Color(0x26FFFFFF),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CircleAvatar(
            radius: 24,
            child: Text(
              creator.displayName.isEmpty
                  ? '?'
                  : creator.displayName[0].toUpperCase(),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  creator.displayName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '@${creator.username} · ${_formatCount(creator.followerCount)} followers',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.white60,
                  ),
                ),
                if (creator.bio.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    creator.bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Colors.white70,
                    ),
                  ),
                ],
                if (creator.topics.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final String topicId in creator.topics)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _selectedTopics.contains(topicId)
                                ? const Color(0x33FF2D55)
                                : const Color(0x1FFFFFFF),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _topicLabel(topicId),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          following
              ? OutlinedButton(
                  key: Key('onboarding_follow_${creator.username}'),
                  onPressed: _saving
                      ? null
                      : () => setState(
                          () => _selectedCreators.remove(creator.username)),
                  child: const Text('Following'),
                )
              : FilledButton.tonal(
                  key: Key('onboarding_follow_${creator.username}'),
                  onPressed: _saving
                      ? null
                      : () => setState(
                          () => _selectedCreators.add(creator.username)),
                  child: const Text('Follow'),
                ),
        ],
      ),
    );
  }
}
