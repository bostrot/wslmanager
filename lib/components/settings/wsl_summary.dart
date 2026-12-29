import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/wsl_size.dart';

/// "8 GB memory, 6 cores, version 2.7": what is set, and which WSL it is.
/// Empty where WSL says nothing and nothing is set.
Future<String> wslSummary(WSLApi api) async {
  final settings = await api.readConfig();
  final memory = parseWslSize(settings['memory'] ?? '', unit: 'GB');
  final processors = parseWslCount(settings['processors'] ?? '');
  final version = (await api.capabilities.load(host: api.host)).version;
  final summary = [
    if (memory != null) 'memoryvalue-text'.i18n(['${_short(memory)} GB']),
    if (processors != null) 'coresvalue-text'.i18n(['$processors']),
    if (version != null)
      'versionvalue-text'.i18n([version.split('.').take(2).join('.')]),
  ].join(', ');
  return summary.isEmpty
      ? ''
      : summary[0].toUpperCase() + summary.substring(1);
}

String _short(double value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(1);
