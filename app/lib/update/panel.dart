import 'package:flutter/material.dart';

import 'controller.dart';

class UpdatePanel extends StatelessWidget {
  const UpdatePanel({super.key, required this.controller});
  final UpdateController controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => ListTile(
      title: Text(switch (controller.status) {
        UpdateStatus.checking => 'Проверка обновлений…',
        UpdateStatus.current => 'Установлена актуальная версия',
        UpdateStatus.available => 'Доступна новая версия',
        UpdateStatus.installing => 'Загрузка и установка обновления…',
        UpdateStatus.completed => 'Обновление завершено',
        UpdateStatus.restart =>
          'Обновление установлено. Требуется перезагрузка Windows.',
        UpdateStatus.failed =>
          'Не удалось проверить или установить обновление.',
      }),
      subtitle: const Text(
        'Обновления устанавливаются автоматически, даже при закрытом интерфейсе.',
      ),
    ),
  );
}
