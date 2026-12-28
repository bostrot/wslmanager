import 'dart:async' show unawaited;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:provider/provider.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/config_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/ai_workspace/shared_settings.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// The AI Workspace's shared-settings writer, or null where the workspace
/// services are not in the tree (a test harness without them).
AiWorkspaceSharedSettingsService? workspaceSharedSettings(
    BuildContext context) {
  try {
    return AiWorkspaceSharedSettingsService(
      workspace: context.read<AiWorkspaceService>(),
      config: context.read<AiWorkspaceConfigService>(),
    );
  } on ProviderNotFoundException {
    return null;
  }
}

/// The user's own AI endpoint, key and model, and the switches for AI.
class AiKeySettings extends SettingsController {
  AiKeySettings({AiService? service}) : service = service ?? AiService();

  final AiService service;
  final TextEditingController baseUrl = TextEditingController();
  final TextEditingController apiKey = TextEditingController();
  final TextEditingController model = TextEditingController();

  List<String> modelSuggestions = [];
  bool modelsLoading = false;
  bool testing = false;
  bool enabled = true;
  bool autoProvision = true;

  void read() {
    baseUrl.text = prefs.getString('ByokBaseUrl') ?? '';
    apiKey.text = service.byokApiKey;
    model.text = prefs.getString('ByokModel') ?? '';
    enabled = AiService.featuresEnabled;
    autoProvision = AiWorkspaceService.autoProvision;
  }

  void setEnabled(bool value) {
    enabled = value;
    changed();
    AiService.setFeaturesEnabled(value);
  }

  void setAutoProvision(bool value) {
    autoProvision = value;
    changed();
    AiWorkspaceService.setAutoProvision(value);
  }

  /// The AI Workspace tools run on the same endpoint, key and model
  /// (bostrot/ai-tasks#81): a change here is pushed into every installed
  /// tool, in the background so saving does not wait on the workspace distro,
  /// and reported through the notification bar.
  void save(AiWorkspaceSharedSettingsService? workspace) {
    final before = AiWorkspaceSharedSettings.fromAssistant();
    service.setByokBaseUrl(baseUrl.text);
    service.setByokApiKey(apiKey.text);
    service.setByokModel(model.text);
    if (workspace != null &&
        AiWorkspaceSharedSettings.fromAssistant() != before) {
      unawaited(workspace.applyCurrentAndNotify());
    }
  }

  /// Fills the autocomplete from the provider, using the values as typed —
  /// waiting for a save would mean probing yesterday's key.
  Future<void> loadModels() async {
    modelsLoading = true;
    changed();
    try {
      final models = await service.listModels(
        baseUrl: baseUrl.text,
        apiKey: apiKey.text,
      );
      if (isGone) return;
      modelSuggestions = models;
      changed();
      Notify.message('ai-models-loaded-text'.i18n(['${models.length}']),
          severity: InfoBarSeverity.success);
    } catch (_) {
      if (!isGone) {
        Notify.message('ai-models-failed-text'.i18n(),
            severity: InfoBarSeverity.error);
      }
    } finally {
      modelsLoading = false;
      changed();
    }
  }

  /// One tiny chat round trip with the values as typed, so "it does not
  /// work" surfaces here and not mid-question in the chat panel.
  Future<void> test() async {
    testing = true;
    changed();
    try {
      await service.testConnection(
        baseUrl: baseUrl.text,
        apiKey: apiKey.text,
        model: model.text,
      );
      Notify.message('ai-test-ok-text'.i18n(),
          severity: InfoBarSeverity.success);
    } catch (_) {
      Notify.message('ai-test-failed-text'.i18n(),
          severity: InfoBarSeverity.error);
    } finally {
      testing = false;
      changed();
    }
  }

  @override
  void dispose() {
    baseUrl.dispose();
    apiKey.dispose();
    model.dispose();
    super.dispose();
  }
}
