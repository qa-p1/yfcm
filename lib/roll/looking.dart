import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/seen.dart';

/// A page that wants to know what is in the photos. While it is open yfcm looks at those it has not seen yet, also
/// without a cable.
mixin Looks<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final SeenKeeper _keeper = ref.read(seenProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_keeper.ask()));
  }

  @override
  void dispose() {
    _keeper.enough();
    super.dispose();
  }
}
