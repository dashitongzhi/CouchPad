import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'app/state.dart';
import 'app/theme.dart';
import 'ui/remote_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final controller = CouchPadController();
  await controller.init();

  runApp(CouchPadApp(controller: controller));
}

class CouchPadApp extends StatelessWidget {
  final CouchPadController controller;

  const CouchPadApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final isSilver = controller.finish == CouchFinish.silver;
        CouchColors.applyFinish(controller.finish);

        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
            statusBarBrightness:
                isSilver ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: CouchColors.bgCanvas,
            systemNavigationBarIconBrightness:
                isSilver ? Brightness.dark : Brightness.light,
          ),
        );

        return ShadApp(
          title: 'CouchPad',
          debugShowCheckedModeBanner: false,
          themeMode: isSilver ? ThemeMode.light : ThemeMode.dark,
          theme: buildCouchShadTheme(CouchFinish.silver),
          darkTheme: buildCouchShadTheme(CouchFinish.spaceBlack),
          home: RemotePage(controller: controller),
        );
      },
    );
  }
}
