import 'package:flutter/scheduler.dart';

class HostTickerProvider implements TickerProvider {
  const HostTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}
