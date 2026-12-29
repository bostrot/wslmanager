import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/api/distro_package.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';
import 'package:wsl2distromanager/components/tools/container_session.dart';
import 'package:wsl2distromanager/components/tools/kube_session.dart';
import 'package:wsl2distromanager/components/tools/mount_session.dart';

import '../fake_cloud.dart';
import '../container_service_test.dart' show psLine;
import '../fake_container_shell.dart';
import '../fake_kubectl_shell.dart';
import '../kube_service_test.dart' show deployment, kubeConfig, kubeList;
import 'package:wsl2distromanager/components/tools/package_session.dart';
import 'support.dart';

/// What the tool pages find in the tests: disks, a cluster, rented servers
/// and documents that only exist here.

class PretendDisks extends MountService {
  PretendDisks({this.disks = const []});

  List<PhysicalDisk> disks;
  final List<String> calls = [];
  List<String> mounted = [];

  /// Thrown by the next command when set.
  Object? failure;

  /// Holds back the answer of mounting a disk.
  Completer<void>? wait;

  void _do(String call) {
    calls.add(call);
    final failure = this.failure;
    if (failure != null) throw failure;
  }

  static String _said(String? partition, String? type, String? options,
          String? name, bool bare) =>
      bare ? 'bare' : '$name/$partition/$type/$options';

  @override
  Future<List<PhysicalDisk>> getPhysicalDisks() async => disks;

  @override
  Future<List<String>> getMountedDisks() async => List.of(mounted);

  @override
  Future<void> mountDisk(String diskPath,
      {String? partition,
      String? type,
      String? options,
      String? name,
      bool bare = false}) async {
    await wait?.future;
    _do('disk $diskPath ${_said(partition, type, options, name, bare)}');
  }

  @override
  Future<void> mountVhd(String vhdPath,
      {String? partition,
      String? type,
      String? options,
      String? name,
      bool bare = false}) async {
    _do('file $vhdPath ${_said(partition, type, options, name, bare)}');
    mounted.add(vhdPath);
  }

  @override
  Future<void> unmount(String disk) async {
    _do('unmount $disk');
    mounted.remove(disk);
  }
}

PhysicalDisk pretendDisk(int index, String model, String size,
        {bool usb = false}) =>
    PhysicalDisk(
      deviceId: '\\\\.\\PHYSICALDRIVE$index',
      model: model,
      size: size,
      index: index,
      interfaceType: usb ? 'USB' : 'SCSI',
      mediaType: 'Fixed hard disk media',
    );

PretendDisks pretendDisks() => PretendDisks(disks: [
      pretendDisk(1, 'Data disk', '931.5 GB'),
      pretendDisk(2, 'USB disk', '119.2 GB', usb: true),
    ])
      ..mounted = [r'D:\disks\photos.vhdx', r'E:\backup\old.vhdx'];

FakeKubectlShell pretendCluster() => FakeKubectlShell()
  ..responses.addAll({
    'config view': kubeConfig(['shop', 'home']),
    'get namespaces': kubeList([
      for (final name in ['default', 'team-shop'])
        {
          'metadata': {'name': name}
        },
    ]),
    'get deployments': kubeList([
      deployment('web', namespace: 'team-shop'),
      deployment('worker', namespace: 'team-shop', ready: 1, replicas: 2),
      deployment('mail', namespace: 'team-shop', ready: 0, replicas: 1),
      deployment('old-import', namespace: 'team-shop', ready: 0, replicas: 0),
    ]),
    'get pods': kubeList([
      {
        'metadata': {'name': 'web-7d9f'},
        'spec': {
          'nodeName': 'node-1',
          'containers': [
            {'name': 'app'}
          ]
        },
        'status': {
          'phase': 'Running',
          'containerStatuses': [
            {'ready': true, 'restartCount': 0}
          ],
        },
      },
    ]),
    'describe': 'Name: web\nReplicas: 3 desired',
    'logs': 'listening on :8080',
  });

/// One with as many ports as get a button, one that fails its check, one a
/// browser has nothing to do with, one paused and one off.
FakeContainerShell pretendContainers() => FakeContainerShell()
  ..responses.addAll({
    'docker ps': [
      psLine('a1', 'shop-web', 'nginx:1.27', 'running', 'Up 2 hours (healthy)',
          '0.0.0.0:8080->80/tcp, [::]:8080->80/tcp'),
      psLine(
          'a2',
          'shop-preview',
          'registry.example.com/shop/preview:main',
          'running',
          'Up 5 minutes (unhealthy)',
          '0.0.0.0:3000-3007->3000-3007/tcp'),
      psLine('a3', 'shop-db', 'postgres:17', 'running', 'Up 2 hours',
          '127.0.0.1:5432->5432/tcp'),
      psLine('a4', 'mail', 'mailpit', 'paused', 'Up 2 hours (Paused)',
          '0.0.0.0:8025->8025/tcp'),
    ].join('\n'),
    'podman ps': psLine(
        'b1', 'old-import', 'python:3.13', 'exited', 'Exited (0) 3 days ago'),
    'docker logs': 'ready on port 80',
  });

CloudServer _server(String id, String name,
        {CloudServerState state = CloudServerState.running,
        String price = '4.51',
        String? from}) =>
    CloudServer(
      id: id,
      name: name,
      state: state,
      provider: CloudProviderId.hetzner,
      ipv4: '192.0.2.$id',
      serverType: 'cx22',
      location: 'fsn1',
      monthlyPrice: price,
      currency: 'EUR',
      labels: from == null ? const {} : {'wslmanager-instance': from},
    );

FakeCloudProvider pretendCloud() => FakeCloudProvider(
      servers: [
        _server('10', 'web-dev-1', from: 'web-dev'),
        _server('11', 'build', state: CloudServerState.off, price: '7.99'),
        _server('12', 'trial', price: ''),
      ],
      catalogueValue: const CloudCatalogue(
        serverTypes: [
          CloudServerType(
              id: '1',
              name: 'cx22',
              cores: 2,
              memoryGb: 4,
              diskGb: 40,
              monthlyPrice: '4.51',
              currency: 'EUR'),
          CloudServerType(
              id: '2',
              name: 'cx32',
              cores: 4,
              memoryGb: 8,
              diskGb: 80,
              monthlyPrice: '7.99',
              currency: 'EUR'),
        ],
        locations: [
          CloudLocation(
              id: '1', name: 'fsn1', city: 'Falkenstein', country: 'DE'),
          CloudLocation(id: '2', name: 'hel1', city: 'Helsinki', country: 'FI'),
        ],
        images: [
          CloudImage(id: '1', name: 'ubuntu-24.04', description: 'Ubuntu 24.04')
        ],
      ),
    );

/// Puts all of it behind the pages, until the test ends.
void pretendTools(
    {PretendDisks? disks,
    FakeKubectlShell? cluster,
    FakeContainerShell? containers,
    FakeCloudProvider? cloud}) {
  final mount = disks ?? pretendDisks();
  final shell = cluster ?? pretendCluster();
  final provider = cloud ?? pretendCloud();
  mountServiceBuilder = () => mount;
  kubeServiceBuilder = () => KubeService(shell: shell);
  final engines = containers ?? pretendContainers();
  containerServiceBuilder =
      () => ContainerService(shell: engines, isWindows: false);
  // Nothing opens in a real browser.
  openContainerUrl = (_) async => true;
  cloudProviderOverride = () => provider;
  packagerBuilder = () => DistroPackager(api: vmBackend() as WSLApi);
  // Only Windows has it otherwise.
  WSLApi.localCloudInitOverride = true;
  addTearDown(() {
    mountServiceBuilder = MountService.new;
    kubeServiceBuilder = KubeService.new;
    containerServiceBuilder = ContainerService.new;
    resetOpenContainerUrl();
    cloudProviderOverride = () => null;
    packagerBuilder = DistroPackager.new;
    WSLApi.localCloudInitOverride = null;
    CloudSession.progress.value = null;
  });
}

/// Two saved ones; after [pumpDesign], which makes their folder.
Future<void> pretendTemplates() async {
  for (final (name, megabytes, about) in const [
    ('node-base', 12, 'Node.js and the tools for the shop'),
    ('plain', 3, ''),
  ]) {
    final file = File(Templates().getTemplateFilePath(name))
      ..parent.createSync(recursive: true);
    // Windows keeps the whole size on the disk, so it stays small.
    file.writeAsBytesSync(Uint8List(megabytes * 1024 * 1024));
    await Templates().setTemplateDescription(name, about);
  }
}

const pretendPlaybook = Playbook(
  name: 'web-server',
  description: 'nginx and the site',
  content: 'packages:\n  - nginx\nruncmd:\n  - systemctl enable nginx\n',
);

/// Exactly these are stored; the stores live as long as the app does.
Future<void> pretendDocuments({bool none = false}) async {
  final configs = CloudInitStore.instance, playbooks = PlaybookStore.instance;
  for (final item in [...configs.items]) {
    await configs.remove(item.name);
  }
  for (final item in [...playbooks.items]) {
    await playbooks.remove(item.name);
    await PlaybookRunStore.instance.forgetPlaybook(item.name);
  }
  if (none) return;
  await configs.save(const CloudInitConfig(
    name: 'dev-tools',
    description: 'git and a user of my own',
    content: '#cloud-config\npackages:\n  - git\n',
  ));
  await playbooks.save(pretendPlaybook);
}

/// A WSL that answers the steps of a playbook.
class PlaybookWsl extends PretendWsl {
  /// The word each step ends with, and what it said before; `changed` when
  /// there are no more.
  final List<(String, String)> answers = [];
  final List<String> steps = [];

  /// Holds every step back until it is done.
  Completer<void>? hold;

  @override
  Future<VmCommandOutput> runInInstance(String instance, String command,
      {String user = 'root',
      String cwd = '',
      Duration timeout = const Duration(minutes: 5)}) async {
    if (!command.contains('WSLM_CHECK=')) {
      return super.runInInstance(instance, command,
          user: user, cwd: cwd, timeout: timeout);
    }
    steps.add(instance);
    await hold?.future;
    final (word, said) =
        answers.isEmpty ? ('changed', '') : answers.removeAt(0);
    return VmCommandOutput(0, '$said\n$kResultMarker$word\n', '');
  }
}
