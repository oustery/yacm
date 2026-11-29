import 'dart:typed_data';

import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_view/photo_view.dart';
import 'package:video_player/video_player.dart';

import '../../core/link_classifier.dart';
import '../../core/mega_crypto.dart';
import '../../service/playback_service.dart';
import '../state/providers.dart';
import '../widgets/player/mega_proxy_server.dart';

final megaProxyProvider = Provider<MegaProxyServer>((ref) {
  final session = ref.watch(sessionProvider);
  return MegaProxyServer(session.dio);
});

/// Fullscreen photo viewer / video player.
class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.args});

  final ViewerArgs args;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  String? _url;
  String? _error;

  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  VlcPlayerController? _vlcController;
  String? _registeredStreamId;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_resolve);
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    _vlcController?.dispose();
    PlaybackService.stop();
    if (_registeredStreamId != null) {
      ref.read(megaProxyProvider).unregister(_registeredStreamId!);
    }
    super.dispose();
  }

  Future<void> _resolve() async {
    final item = widget.args.item;
    final providers = ref.read(cloudProvidersProvider);
    final provider = providers[widget.args.providerType]!;
    final result =
        await provider.getStreamUrl(item, password: widget.args.password);
    if (!mounted) {
      return;
    }
    var url = '';
    String? failureMessage;
    result.when(
      success: (value) => url = value,
      failure: (failure) => failureMessage = failure.message,
    );
    if (url.isEmpty) {
      setState(() => _error = failureMessage ?? 'Не удалось получить поток');
      return;
    }
    final key32raw = item.extra['key32'];
    if (widget.args.providerType == CloudProviderType.mega &&
        !item.isFolder &&
        key32raw is String &&
        key32raw.isNotEmpty) {
      final Uint8List key32 = megaBase64Decode(key32raw);
      final proxy = ref.read(megaProxyProvider);
      await proxy.start();
      final source = MegaStreamSource(
        id: item.id,
        tempUrl: url,
        key32: key32,
        size: item.size ?? 0,
        dio: proxy.dio,
      );
      _registeredStreamId = item.id;
      url = proxy.register(source);
    }
    await _playOrShow(url);
  }

  Future<void> _playOrShow(String url) async {
    if (!mounted) {
      return;
    }
    setState(() => _url = url);
    final item = widget.args.item;
    if (item.isImage) {
      return;
    }
    if (!item.isVideo) {
      return;
    }
    try {
      await [Permission.notification].request();
      await PlaybackService.start(item.name);
    } catch (_) {
      // Service notification is optional; streaming continues without it.
    }
    if (!mounted) {
      return;
    }
    if (item.needsVlc) {
      final controller = VlcPlayerController.network(url, autoPlay: true);
      _vlcController = controller;
      setState(() {});
      return;
    }
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    _videoController = controller;
    try {
      await controller.initialize();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Не удалось инициализировать видео');
      }
      return;
    }
    if (!mounted) {
      return;
    }
    final chewie = ChewieController(
      videoPlayerController: controller,
      autoPlay: true,
      looping: false,
    );
    _chewieController = chewie;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.args.item;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          item.name,
          style: const TextStyle(color: Colors.white),
        ),
      ),
      body: Center(child: _buildBody(item)),
    );
  }

  Widget _buildBody(dynamic item) {
    if (_error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.error_outline, color: Colors.white54, size: 48),
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(color: Colors.white70),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    if (_url == null) {
      return const CircularProgressIndicator();
    }
    if (item.isImage) {
      return PhotoView(
        imageProvider: NetworkImage(_url!),
        backgroundDecoration: const BoxDecoration(color: Colors.black),
      );
    }
    if (_chewieController != null) {
      return Chewie(controller: _chewieController!);
    }
    if (_vlcController != null) {
      return VlcPlayer(
        controller: _vlcController!,
        aspectRatio: _vlcController!.value.aspectRatio,
      );
    }
    return const CircularProgressIndicator();
  }
}
