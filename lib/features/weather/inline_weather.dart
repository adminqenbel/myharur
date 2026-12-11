import 'package:flutter/material.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/models/weather.dart';
import '../../core/services/weather_service.dart';
import '../../core/theme/app_theme.dart';
import 'weather_visuals.dart';

/// The current temperature is shown beside the town selector on Home.
class InlineWeather extends StatefulWidget {
  const InlineWeather({super.key, required this.location, required this.onTap});

  final WeatherLocation location;
  final VoidCallback onTap;

  @override
  State<InlineWeather> createState() => _InlineWeatherState();
}

class _InlineWeatherState extends State<InlineWeather> {
  late Future<WeatherReport?> _forecast = WeatherService.fetch(widget.location);

  @override
  void didUpdateWidget(covariant InlineWeather oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location.id != widget.location.id) {
      _forecast = WeatherService.fetch(widget.location);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return FutureBuilder<WeatherReport?>(
      key: ValueKey(widget.location.id),
      future: _forecast,
      initialData: WeatherService.cached(widget.location),
      builder: (context, snapshot) {
        final current = snapshot.data?.current;
        return Tooltip(
          message: t.weatherTitle,
          child: TextButton.icon(
            onPressed: widget.onTap,
            icon: Icon(
              current == null
                  ? Icons.cloud_outlined
                  : weatherIcon(current.condition, current.isDay),
              size: 16,
            ),
            label: Text(
              current == null
                  ? t.tabWeather
                  : '${current.temp.round()}° · ${conditionLabel(t, current.condition)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: TextButton.styleFrom(
              foregroundColor: context.appColors.secondaryLabel,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              textStyle: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 12),
            ),
          ),
        );
      },
    );
  }
}
