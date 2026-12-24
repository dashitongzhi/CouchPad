import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'app/state.dart';
import 'app/theme.dart';
import 'ui/remote_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final controller = LazyDeckController();
  await controller.init();

  runApp(LazyDeckApp(controller: controller));
}

class LazyDeckApp extends StatelessWidget {
  final LazyDeckController controller;

  const LazyDeckApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final effectiveFinish = resolveLazyDeckFinish(controller.finish);
        final isSilver = effectiveFinish == LazyDeckFinish.silver;
        LazyDeckColors.applyFinish(controller.finish);

        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
            statusBarBrightness:
                isSilver ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: LazyDeckColors.bgCanvas,
            systemNavigationBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
          ),
        );

        return ShadApp(
          title: 'LazyDeck',
          debugShowCheckedModeBanner: false,
          themeMode: isSilver ? ThemeMode.light : ThemeMode.dark,
          theme: buildLazyDeckShadTheme(LazyDeckFinish.silver),
          darkTheme: buildLazyDeckShadTheme(LazyDeckFinish.spaceBlack),
          home: RemotePage(controller: controller),
        );
      },
    );
  }
}
