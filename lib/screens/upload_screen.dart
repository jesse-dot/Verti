import 'package:material_ui/material_ui.dart';

import '../data/account_controller.dart';
import '../data/api_client.dart';
import '../data/upload_picker.dart';
import '../models/feed_topic.dart';

/// Pick a video, add a caption and topics, and upload it.
class UploadScreen extends StatefulWidget {
  const UploadScreen({
    super.key,
    required this.controller,
    this.picker = const FilePickerVideoPicker(),
  });

  final AccountController controller;
  final VideoPicker picker;

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  final TextEditingController _caption = TextEditingController();
  final Set<String> _topics = <String>{};
  PickedVideo? _video;
  bool _busy = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final PickedVideo? picked = await widget.picker.pick();
    if (picked != null && mounted) setState(() => _video = picked);
  }

  Future<void> _upload() async {
    final PickedVideo? video = _video;
    if (video == null) {
      setState(() => _error = 'Choose a video first');
      return;
    }
    if (_caption.text.trim().isEmpty) {
      setState(() => _error = 'Add a caption');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      await widget.controller.repository.uploadVideo(
        bytes: video.bytes,
        filename: video.name,
        caption: _caption.text.trim(),
        topics: _topics.toList(),
      );
      if (!mounted) return;
      setState(() {
        _success = 'Uploaded! Your clip is processing and will appear soon.';
        _video = null;
        _caption.clear();
        _topics.clear();
      });
      // Best-effort refresh so new badges show up.
      widget.controller.refresh().catchError((Object _) {});
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload a clip')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: <Widget>[
              OutlinedButton.icon(
                key: const Key('upload_pick'),
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.video_file),
                label: Text(_video?.name ?? 'Choose video'),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('upload_caption'),
                controller: _caption,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'Caption'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final FeedTopic t in TopicCatalog.defaultTopics)
                    FilterChip(
                      key: Key('upload_topic_${t.id}'),
                      label: Text(t.shortLabel),
                      selected: _topics.contains(t.id),
                      onSelected: _busy
                          ? null
                          : (bool on) => setState(
                              () => on ? _topics.add(t.id) : _topics.remove(t.id)),
                    ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!,
                      key: const Key('upload_error'),
                      style: const TextStyle(color: Colors.redAccent)),
                ),
              if (_success != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_success!, key: const Key('upload_success')),
                ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('upload_submit'),
                onPressed: _busy ? null : _upload,
                child: _busy
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Upload'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
