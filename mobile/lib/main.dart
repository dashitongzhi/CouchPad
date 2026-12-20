import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'app/state.dart';
import 'app/theme.dart';
import 'ui/remote_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final controller = LoafController();
  await controller.init();

  runApp(LoafApp(controller: controller));
}

class LoafApp extends StatelessWidget {
  final LoafController controller;

  const LoafApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final isSilver = controller.finish == LoafFinish.silver;
        LoafColors.applyFinish(controller.finish);

        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
            statusBarBrightness:
                isSilver ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: LoafColors.bgCanvas,
            systemNavigationBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
          ),
        );

        return ShadApp(
          title: 'Loaf',
          debugShowCheckedModeBanner: false,
          themeMode: isSilver ? ThemeMode.light : ThemeMode.dark,
          theme: buildLoafShadTheme(LoafFinish.silver),
          darkTheme: buildLoafShadTheme(LoafFinish.spaceBlack),
          home: RemotePage(controller: controller),
        );
      },
    );
  }
}
