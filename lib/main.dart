import 'package:flutter/services.dart';
import 'package:geges_smartbarber/app/bootstrap.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';

Future<void> main() => bootstrap(
      appFlavor == 'partner' ? AppFlavor.partner : AppFlavor.customer,
    );
