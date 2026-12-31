import '../bridge/api/fake.dart';
import 'capture.dart';
import 'hands.dart';

/// Films without a camera: a tune in place of a microphone, and a lens that can be pulled.
class FakeHands implements FilmHands {
  FakeHands({this.disk});

  /// Answers for the things of a real computer.
  final FilmHands? disk;
  double _focus = 0.5;

  @override
  Future<FilmCan> can(Lens lens) async => FilmCan(
    fastest: const {480: 60, 720: 60, 1080: 60, 2160: 30},
    fast: const {},
    steady: const {'off', 'normal', 'strong'},
    pulls: lens.focus,
    disk: true,
    listens: true,
  );

  @override
  Future<void> ready(FeedWish? wish) async => fakePace(fps: wish?.fps ?? 30);
  @override
  Future<List<Ear>> ears() async => const [(id: '', name: 'Usual'), (id: 'two', name: 'On a cable')];

  @override
  Future<Heard> hear(String ear, {required bool ask, required bool listen}) async {
    await fakeSound(on_: true);
    return Heard.yes;
  }

  @override
  Future<void> deaf() => fakeSound(on_: false);
  @override
  Future<double?> focus() async => _focus;

  @override
  Future<void> focusTo(double at) async {
    _focus = at;
    fakeFocus(at: at);
  }

  @override
  Future<int?> battery() async => 82;
  @override
  Future<double?> room(String folder) async => await disk?.room(folder) ?? 64e9;
  @override
  Future<void> beep() async => disk?.beep();
  @override
  Future<String?> chooseDisk() async => disk?.chooseDisk();
  @override
  Future<List<double>?> eyes(List<String> paths) async => null;
  @override
  Future<void> direct(
    String path, {
    required int short,
    required double fps,
    required String kind,
    required bool sound,
  }) async => throw UnsupportedError('the engine writes all films here');
  @override
  Future<double> directEnd() async => 0;
}
