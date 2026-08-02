import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'app.dart';
import 'platform/service/tapshare_foreground_service.dart';

import 'presentation/bloc/transfer_cubit.dart';
import 'platform/service/notification_service.dart';

TransferCubit? globalTransferCubit;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await Hive.openBox('settings');
  TapShareForegroundService.init();
  await NotificationService.init();
  
  globalTransferCubit = TransferCubit();
  
  runApp(const TapShareApp());
}
