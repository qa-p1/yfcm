import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../darkroom.dart';
import '../errors.dart';
import '../files/share.dart';
import '../widgets/glass.dart';
import 'jobs.dart';

String bytesWords(num bytes) => bytes >= 1e9
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : bytes >= 1e6
    ? '${(bytes / 1e6).toStringAsFixed(bytes >= 1e7 ? 0 : 1)} MB'
    : '${(bytes / 1e3).round()} KB';

/// How far a film is, a way to stop it, and where it goes when it is ready.
class JobView extends ConsumerStatefulWidget {
  const JobView(this.id, {super.key, this.says});
  final int id;

  /// One more sentence for when it is ready.
  final String? says;

  /// How many of these are on the screen. Nothing has to say the same twice.
  static final seen = ValueNotifier(0);

  @override
  ConsumerState<JobView> createState() => _JobViewState();
}

class _JobViewState extends ConsumerState<JobView> {
  bool _busy = false;
  bool _kept = false;

  /// The job goes away with this view, but what was seen last stays until it is gone.
  FilmJob? _last;

  static final _phone = Platform.isIOS || Platform.isAndroid;

  @override
  void dispose() {
    final jobs = _jobs;
    WidgetsBinding.instance.addPostFrameCallback((_) => JobView.seen.value--);
    if (_last?.over ?? false) unawaited(Future(() => jobs.forget(widget.id)));
    super.dispose();
  }

  late final FilmJobs _jobs = ref.read(filmJobsProvider.notifier);

  @override
  void initState() {
    super.initState();
    _jobs;
    // Others listen, and they cannot be built anew while this one is.
    WidgetsBinding.instance.addPostFrameCallback((_) => JobView.seen.value++);
  }

  Future<void> _do(Future<void> Function(FilmJob) what) async {
    final job = _last;
    if (job == null || _busy) return;
    setState(() => _busy = true);
    try {
      await what(job);
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.saveFailed, e).trouble;
      if (mounted) showYfToast(context, '${t.what} ${t.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep(FilmJob job) async {
    if (job.film case final film?) {
      final said = await const MethodChannel('yfcm/live')
          .invokeMethod<String>('addLive', {'photo': job.file.path, 'film': film.path});
      if (said == 'refused') throw YfTrouble(Trouble.photosRefused);
      if (said != 'ok') throw YfTrouble(Trouble.saveFailed, said);
    } else {
      await ref.read(handOverProvider)(job.file, p.basename(job.file.path));
    }
    if (mounted) setState(() => _kept = true);
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(filmJobsProvider.select((all) => all.where((j) => j.id == widget.id).firstOrNull)) ?? _last;
    if (job == null) return const SizedBox();
    _last = job;
    final c = context.yf;
    final words = job.trouble != null
        ? '${job.trouble!.what} ${job.trouble!.out}'
        : job.over
        ? '${job.wide} × ${job.high}, ${bytesWords(job.bytes)}'
        : 'It goes on when you close this.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(
          job.over ? (job.trouble == null ? '${job.name} ready' : job.name) : '${job.name} is being made',
          style: YfType.heading.copyWith(color: c.ink),
        ),
        const SizedBox(height: 14),
        if (!job.over)
          Semantics(
            label: YfWords.of('Done'),
            value: YfWords.of('${(job.done * 100).round()} percent'),
            child: Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: job.done,
                      minHeight: 6,
                      color: c.accent,
                      backgroundColor: c.line,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(38),
                  child: YfText(
                    '${(job.done * 100).round()}%',
                    textAlign: TextAlign.end,
                    style: YfType.numberSmall.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        YfText(words, style: YfType.body.copyWith(color: c.inkSoft)),
        if (job.ready && widget.says != null) YfText(widget.says!, style: YfType.body.copyWith(color: c.inkSoft)),
        const SizedBox(height: 16),
        if (job.ready) ...[
          YfPrimaryButton(
            label: job.film != null ? 'Put it with your photos' : (_phone ? 'Share' : 'Save'),
            icon: _phone && job.film == null ? Ph.export : Ph.downloadSimple,
            busy: _busy,
            onTap: _kept && (job.film != null || !_phone)
                ? null
                : () => unawaited(_do(job.film != null || !_phone ? _keep : (j) => shareFiles([j.file.path]))),
          ),
          const SizedBox(height: 8),
          if (job.film == null)
            YfQuietButton(
              label: _phone ? (_kept ? 'It is with your photos' : 'Put it with your photos') : 'Show it in its folder',
              onTap: _busy || (_phone && _kept)
                  ? null
                  : () => unawaited(_do(_phone ? _keep : (j) => shareFiles([j.file.path]))),
            ),
          if (_kept)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: YfText(
                _phone ? 'It is with your photos.' : 'It is in your pictures, in the folder yfcm.',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: c.inkSoft),
              ),
            ),
        ] else if (job.over)
          YfQuietButton(label: 'Close', onTap: () => Navigator.pop(context))
        else
          YfQuietButton(
            label: 'Stop',
            onTap: () {
              Navigator.pop(context);
              _jobs.stop(job.id);
            },
          ),
      ],
    );
  }
}

Future<void> showJob(BuildContext context, int id) => showYfSheet<void>(context, builder: (_) => JobView(id));

/// Says on every page that a film is being made, and that one is ready. The camera page stays free, and so does a page
/// that shows the same in its sheet.
class JobsPill extends ConsumerWidget {
  const JobsPill({super.key, required this.child, required this.sheet, required this.hidden});
  final Widget child;

  /// The ground for a sheet: this stands above all pages.
  final BuildContext? Function() sheet;

  /// Tells when it must not be seen.
  final ValueListenable<bool> hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = [
      for (final j in ref.watch(filmJobsProvider))
        if (!j.quiet || !j.over) j,
    ];
    return Stack(
      children: [
        child,
        ListenableBuilder(
          listenable: Listenable.merge([hidden, JobView.seen]),
          builder: (context, _) => _pill(context, jobs),
        ),
      ],
    );
  }

  Widget _pill(BuildContext context, List<FilmJob> jobs) {
    final job = jobs.where((j) => !j.over).firstOrNull ?? jobs.lastOrNull;
    final off = job == null || JobView.seen.value > 0 || hidden.value;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 58,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: off,
        child: AnimatedOpacity(
          opacity: off ? 0 : 1,
          duration: pace(context, 200),
          child: job == null
              ? const SizedBox(height: 44)
              : Center(
                  child: Tap(
                    label: job.over
                        ? '${job.name} ready'
                        : '${job.name} is being made, ${(job.done * 100).round()} percent',
                    round: 22,
                    tip: false,
                    onTap: () {
                      if (sheet() case final ground?) unawaited(showJob(ground, job.id));
                    },
                    child: Glass(
                      radius: 22,
                      padding: const EdgeInsets.fromLTRB(12, 9, 16, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox.square(
                            dimension: 18,
                            child: job.over
                                ? Icon(
                                    job.trouble == null ? PhFill.checkCircle : PhFill.warning,
                                    size: 18,
                                    color: context.yf.accentText,
                                  )
                                : CircularProgressIndicator(
                                    value: job.done,
                                    strokeWidth: 3,
                                    color: context.yf.accent,
                                    backgroundColor: context.yf.line,
                                  ),
                          ),
                          const SizedBox(width: 9),
                          YfText(
                            job.over
                                ? (job.trouble == null ? '${job.name} ready' : 'The film could not be made')
                                : '${job.name}, ${(job.done * 100).round()}%',
                            style: YfType.strong.copyWith(color: context.yf.ink, decoration: TextDecoration.none),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
