import 'package:flutter/services.dart' show MethodChannel;
import 'choices.dart';
import 'dart:async';
import 'packs.dart';
import 'workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'web_stub.dart' if (dart.library.js_interop) 'web_ui.dart' as browser;
import 'invitation.dart';
import 'public_node.dart';
import 'community_pass.dart';
import 'lan_stub.dart' if (dart.library.io) 'lan_native.dart';
import 'session.dart';
import 'room.dart';
import 'voice_profile.dart';
import 'voice_store.dart';
import 'updates.dart';
import 'local_profile.dart';
import 'output_route.dart';
import 'station_widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show navigator, MediaDeviceInfo;

const mint = Color(0xffaca2ff);
const panel = Color(0xff12131e);
const dark = Color(0xff171823);
const soft = Color(0xffa5a9c1);
const edge = Color(0xff313347);
const live = Color(0xff65dec0);
const raised = Color(0xff202231);

Future<void> main(List<String> args) async {
  if (kIsWeb) {
    browser.main();
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 12 * 1024 * 1024;
  PaintingBinding.instance.imageCache.maximumSize = 48;
  await packs.load();
  runApp(const VoxTower());
  WidgetsBinding.instance.addPostFrameCallback((_) => packs.start(args));
}

class VoxTower extends StatelessWidget {
  const VoxTower({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: packs,
      builder: (_, _) {
        final accent = skin('accent', mint);
        final surface = skin('panel', panel);
        final background = skin('background', dark);
        final theme = ThemeData.dark(useMaterial3: true);
        return MaterialApp(
          navigatorKey: packs.nav,
          builder: (_, child) =>
              IconPackScope(pack: packs.items['icons'], child: child!),
          title: 'VoxTower',
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(
              bodyColor: skin('text', const Color(0xfff3f3fc)),
              displayColor: skin('text', const Color(0xfff3f3fc)),
            ),
            colorScheme: theme.colorScheme.copyWith(
              primary: accent,
              onPrimary: dark,
              surface: surface,
              secondary: accent,
              onSurface: skin('text', const Color(0xfff3f3fc)),
              onSurfaceVariant: soft,
              surfaceContainer: raised,
              outline: const Color(0xff686b87),
              outlineVariant: edge,
              surfaceContainerHighest: const Color(0xff37394e),
            ),
            scaffoldBackgroundColor: background,
            hoverColor: accent.withValues(alpha: .075),
            highlightColor: accent.withValues(alpha: .08),
            splashColor: accent.withValues(alpha: .09),
            dialogTheme: DialogThemeData(
              backgroundColor: skin('panel', raised),
              surfaceTintColor: Colors.transparent,
              titleTextStyle: const TextStyle(
                color: Color(0xfff3f3fc),
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(21),
                side: const BorderSide(color: edge),
              ),
            ),
            popupMenuTheme: PopupMenuThemeData(
              color: skin('panel', raised),
              surfaceTintColor: Colors.transparent,
              elevation: 12,
              shadowColor: Colors.black54,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: edge),
              ),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: skin('panel', raised),
              dragHandleColor: soft,
            ),
            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: soft,
                hoverColor: accent.withValues(alpha: .1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
            ),
            switchTheme: SwitchThemeData(
              thumbIcon: const WidgetStatePropertyAll(Icon(null)),
              trackOutlineColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
              trackColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Color.lerp(accent, dark, .2)
                    : const Color(0xff444760),
              ),
              thumbColor: const WidgetStatePropertyAll(Color(0xfff7f6ff)),
            ),
            segmentedButtonTheme: SegmentedButtonThemeData(
              style: ButtonStyle(
                visualDensity: VisualDensity.comfortable,
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 5, vertical: 11),
                ),
                side: const WidgetStatePropertyAll(BorderSide(color: edge)),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.selected) ? accent : soft,
                ),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Color.alphaBlend(
                          accent.withValues(alpha: .18),
                          background,
                        )
                      : background,
                ),
              ),
            ),
            sliderTheme: SliderThemeData(
              trackHeight: 5,
              inactiveTrackColor: const Color(0xff40435b),
              activeTrackColor: accent,
              thumbColor: accent,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 17),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: background,
              labelStyle: const TextStyle(color: soft, fontSize: 15),
              hintStyle: const TextStyle(color: soft, fontSize: 14),
              prefixIconColor: soft,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xff393b51)),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: accent, width: 1.5),
              ),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: dark,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            dividerColor: edge,
            dividerTheme: const DividerThemeData(color: edge),
            listTileTheme: const ListTileThemeData(
              iconColor: soft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0xff415361)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          home: const Lobby(),
        );
      },
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Theme.of(context).colorScheme.primary,
              skin('accent', const Color(0xff6755e9)),
            ],
          ),
        ),
        child: const Icon(
          Icons.graphic_eq_rounded,
          color: Colors.white,
          size: 25,
        ),
      ),
      const SizedBox(width: 11),
      const Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'VoxTower',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 23,
              letterSpacing: -.8,
            ),
          ),
        ),
      ),
    ],
  );
}

class Lobby extends StatefulWidget {
  const Lobby({super.key});
  @override
  State<Lobby> createState() => _LobbyState();
}

enum _Scope { local, lan, online }

class _LobbyState extends State<Lobby> {
  final name = TextEditingController();
  final site = TextEditingController(
    text: const String.fromEnvironment(
      'VOX_SITE',
      defaultValue: 'http://127.0.0.1:8787',
    ),
  );
  final link = TextEditingController();
  late bool hosting = canHost && link.text.isEmpty;
  final publicAddress = TextEditingController();
  final hostKey = TextEditingController();
  bool sponsor = false, readingPass = false;
  CommunityPass? accessPass;
  Future<void> managePass(String op) async {
    if (readingPass) return;
    setState(() {
      readingPass = true;
      error = null;
    });
    try {
      if (op == 'remove') {
        await removeCommunityPass();
        accessPass = null;
        return;
      }
      final value = op == 'load'
          ? await savedCommunityPass()
          : await importCommunityPass();
      if (value != null || op == 'load') accessPass = value;
    } catch (_) {
      if (mounted) {
        setState(() => error = '凭据无效、已过期或签名不匹配。请导入有效的 .voxpass 文件。');
      }
    } finally {
      if (mounted) setState(() => readingPass = false);
    }
  }

  final stationFields = StationFields();
  final book = Bookmarks();
  bool formOpen = false;
  bool _inRoom = false;
  int selection = 0;
  void open(bool station, bool create, {bool quick = false}) {
    selection++;
    setState(() {
      error = report = null;
      stationFields.clearSecrets();
      permanent = station;
      hosting = canHost && create;
      formOpen = true;
    });
    if (canHost && !quick && inputs.isEmpty) {
      unawaited(
        voiceReady.then((_) {
          if (mounted && inputs.isEmpty) return refreshInputs();
        }),
      );
    }
  }

  void closeForm() {
    selection++;
    setState(() {
      stationFields.clearSecrets();
      hostKey.clear();
      error = report = null;
      formOpen = false;
    });
  }

  Future<void> choose(String site, bool quick) async {
    open(true, false, quick: quick);
    final token = selection;
    stationFields.site.text = site;
    name.text = book.items[site]?['nick'] ?? '';
    try {
      final password = await book.read(site);
      if (!mounted ||
          token != selection ||
          stationFields.site.text != site ||
          stationFields.password.text.isNotEmpty ||
          !permanent) {
        return;
      }
      if (password != null) {
        setState(() {
          final (server, personal) = SavedLogin.unpack(password);
          stationFields.password.text = server;
          stationFields.personal.text = personal;
          stationFields.mode = personal.isEmpty ? 'guest' : 'login';
          stationFields.remember = true;
        });
        if (quick && name.text.isNotEmpty) {
          await _enter();
          return;
        }
      }
      if (quick && canHost && inputs.isEmpty && mounted) {
        unawaited(refreshInputs());
      }
    } catch (_) {
      if (mounted && selection == token) {
        setState(() => error = '无法读取本机密码，请重新输入。');
      }
    }
  }

  Future<void> forget(String site) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除本机收藏？'),
        content: Text('同时清除 $site 已记住的密码。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (yes == true &&
        await book.update(site, remove: true) &&
        voice.options.lastStation == site) {
      voice.options.lastStation = '';
      await saveVoice();
    }
  }

  bool permanent = false;
  _Scope scope = _Scope.local;
  bool get lan => scope == _Scope.lan;
  bool get online => hosting && scope == _Scope.online;
  bool starting = false, scanning = false, checking = false;
  String? report;
  Future<void> checkNode() async {
    if (checking) return;
    final original = hosting ? publicAddress.text : link.text;
    setState(() {
      checking = true;
      report = null;
      error = null;
    });
    try {
      final node = hosting
          ? publicSite(original)
          : Invitation.parse(original).site;
      final message = await checkPublicNode(node);
      if (mounted && original == (hosting ? publicAddress.text : link.text)) {
        report = message;
      }
    } on FormatException catch (e) {
      error = e.message;
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Map<String, String> networks = {};
  String? address;

  Future<void> refreshNetworks() async {
    if (scanning) return;
    setState(() {
      scanning = true;
      error = null;
    });
    try {
      final found = await lanInterfaces();
      if (!mounted) return;
      networks = found;
      if (!found.containsKey(address)) address = found.keys.firstOrNull;
      if (address == null) error = '没有找到可用的局域网 IPv4，请连接 Wi-Fi 或有线网络后刷新。';
    } catch (_) {
      if (mounted) error = '无法读取网卡，请检查网络后重试。';
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  final voice = VoiceStore();
  late final safety = LocalProfile(voice, book);
  late final releases = ReleaseManager(voice.options, saveVoice)
    ..beforeInstall = safety.checkpoint;
  Future<void> openSafety() async {
    await Future.wait([voiceReady, bookReady]);
    if (!mounted) return;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SafetyPanel(safety),
    );
    if (!mounted) return;
    setState(() {
      selection++;
      stationFields.clearSecrets();
      profile = voice.options.profile ?? VoiceProfile.noise;
      microphone = voice.options.microphone;
    });
  }

  Future<void> showUpdates() async {
    await voiceReady;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        content: SizedBox(
          width: 410,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.shield_outlined),
                  label: const Text('安全与备份'),
                  onPressed: () {
                    Navigator.pop(c);
                    unawaited(openSafety());
                  },
                ),
                const SizedBox(height: 12),
                releases.panel(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  late final Future<void> voiceReady;
  String missingShown = '';
  Future<void> saveVoice() async {
    try {
      await voice.save();
    } catch (_) {
      if (mounted) setState(() => error = '无法保存本机声音设置。');
    }
  }

  void chooseProfile(VoiceProfile next) {
    setState(() => profile = next);
    voice.options.profile = next;
    unawaited(saveVoice());
  }

  void chooseInput(String id, String label) {
    if (!mounted) return;
    setState(() {
      input = id;
      if (id.isNotEmpty) inputs[id] = label;
      inputWarning = null;
    });
    voice.options
      ..input = id
      ..inputLabel = label;
    unawaited(saveVoice());
  }

  Future<void> restoreVoice() async {
    await voice.load();
    if (!mounted) return;
    unawaited(releases.initializeStartup());
    releases.autoCheck();
    final o = voice.options;
    setState(() {
      if (voice.recovered) error = '上次设置文件不完整，已恢复本机备用设置。';
      profile = o.profile ?? profile;
      microphone = o.microphone;
    });
    if (canHost && (o.input.isNotEmpty || o.output.isNotEmpty)) {
      await refreshInputs();
    }
  }

  bool microphone = true;
  VoiceProfile profile = VoiceProfile.noise;
  String input = '';
  late final output = OutputRoute(windows: canHost);
  Map<String, String> inputs = {};
  bool loading = false;
  String? inputWarning;

  @override
  void initState() {
    super.initState();
    output.onSelected = (id, label) {
      voice.options
        ..output = id
        ..outputLabel = label;
      unawaited(saveVoice());
    };
    voiceReady = restoreVoice();
    unawaited(_startup());
  }

  late final Future<void> bookReady = book.load();
  Future<void> _startup() async {
    await Future.wait([voiceReady, bookReady]);
    if (!mounted ||
        selection != 0 ||
        starting ||
        formOpen ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final o = voice.options;
    if (!o.autoConnect || book.items[o.lastStation]?['secret'] == null) return;
    await choose(o.lastStation, true);
  }

  Future<void> refreshInputs() async {
    if (loading || !mounted) return;
    setState(() => loading = true);
    try {
      final devices = output.directCall
          ? <MediaDeviceInfo>[]
          : await navigator.mediaDevices.enumerateDevices();
      if (!mounted) return;
      final o = voice.options;
      output.choice = o.output;
      await output.load(devices);
      if (!mounted) return;
      inputs = {
        for (final d in devices)
          if (d.kind == 'audioinput' && d.deviceId.isNotEmpty)
            d.deviceId: d.label.isEmpty ? '未命名麦克风' : d.label,
      };
      inputWarning = canHost && inputs.isEmpty ? '未检测到设备，请检查麦克风后刷新。' : null;
      input = inputs.containsKey(o.input) ? o.input : '';
      if (o.input.isNotEmpty && input.isEmpty) {
        inputWarning = '原麦克风不可用，当前使用自动选择。';
      }
      await warnMissing(inputs.keys, output.devices.keys);
    } catch (_) {
      if (!mounted) return;
      inputWarning = '暂时无法列出设备，可以刷新后重试。';
      input = output.choice = '';
      await warnMissing(const [], const []);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> warnMissing(Iterable<String> ins, Iterable<String> outs) async {
    final o = voice.options;
    final missing = o.missingDevices(ins, outs, checkInput: canHost).join('\n');
    if (missing.isEmpty) {
      missingShown = '';
      return;
    }
    if (missingShown == missing || !mounted) return;
    missingShown = missing;
    final forget = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('上次使用的设备不可用'),
        content: Text('$missing\n\n本次将使用自动选择，入房后保持静音。可连接设备后刷新，或在设置中重新选择。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('忘记失效设备'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('保留并继续'),
          ),
        ],
      ),
    );
    if (forget == true && mounted) {
      if (canHost && !ins.contains(o.input)) o.input = o.inputLabel = '';
      if (!outs.contains(o.output)) o.output = o.outputLabel = '';
      await saveVoice();
    }
  }

  String? error;

  @override
  void dispose() {
    releases.dispose();
    book.dispose();
    name.dispose();
    site.dispose();
    publicAddress.dispose();
    hostKey.dispose();
    stationFields.dispose();
    link.dispose();
    super.dispose();
  }

  Future<void> _scanInvite() async {
    final request = selection;
    try {
      final raw = await const MethodChannel(
        'voxtower/audio',
      ).invokeMethod<String>('scanInvite');
      if (!mounted ||
          request != selection ||
          raw == null ||
          hosting ||
          permanent) {
        return;
      }
      final invite = Invitation.parse(raw);
      if (invite.pin == null && !invite.browserSafe) {
        throw const FormatException();
      }
      setState(() {
        link.text = invite.toString();
        error = report = null;
      });
    } on FormatException {
      if (mounted) setState(() => error = '这不是有效的 VoxTower 邀请二维码。');
    } catch (_) {
      if (mounted) setState(() => error = '无法扫码，请允许使用相机，或粘贴邀请链接。');
    }
  }

  Future<void> _enter() async {
    if (starting || checking || output.busy) return;

    final nick = name.text.trim();
    if (nick.isEmpty || nick.runes.length > 24) {
      setState(() => error = '请输入 1～24 个字符的昵称。');
      return;
    }
    LanHost? server;
    final managed = !permanent && hosting && lan;
    try {
      final invite = hosting || permanent ? null : Invitation.parse(link.text);
      if (invite != null &&
          !canHost &&
          Invitation.localOnly(invite.site.host)) {
        throw const FormatException('这个链接只适用于房主电脑。请让房主开启「局域网开房」，再复制手机邀请。');
      }
      final token = selection;
      setState(() => starting = true);
      await voiceReady;
      if (!mounted || token != selection || checking || output.busy) return;
      if (defaultTargetPlatform == TargetPlatform.android) {
        await output.initializeAndroid(voice.options.androidRoute);
        if (!mounted || token != selection) return;
      }
      if (!output.mediaRoute &&
          (voice.options.input.isNotEmpty || voice.options.output.isNotEmpty)) {
        await refreshInputs();
        if (!mounted || token != selection) return;
      }
      if (managed) {
        if (address == null || scanning) {
          throw const FormatException('请先选择电脑和手机共用的局域网。');
        }
        setState(() => starting = true);
        server = await LanHost.start(address!);
      }
      final uri = permanent
          ? stationSite(stationFields.site.text)
          : online
          ? publicSite(publicAddress.text)
          : server != null
          ? Uri.parse('http://127.0.0.1:8788')
          : invite?.site ?? Invitation.parseSite(site.text);
      if (permanent &&
          stationFields.mode != 'guest' &&
          stationFields.personal.text.isEmpty) {
        throw const FormatException('请输入个人密码。');
      }
      if (permanent &&
          stationFields.mode == 'recover' &&
          (stationFields.code.text.trim().isEmpty ||
              stationFields.personal.text != stationFields.repeat.text)) {
        throw const FormatException('请输入恢复码并确认两次新密码一致。');
      }
      if (permanent && stationFields.password.text.isEmpty) {
        throw const FormatException('请输入服务器密码。');
      }
      if (!permanent &&
          online &&
          sponsor &&
          (accessPass == null ||
              accessPass!.expired ||
              uri.origin != communitySite)) {
        throw const FormatException('请先导入有效的公益开房凭据。');
      }
      if (!permanent &&
          online &&
          !sponsor &&
          !RegExp(r'^[^\s]{20,128}$').hasMatch(hostKey.text.trim())) {
        throw const FormatException('请输入私人开房密钥，访客请切到「加入临时房」。');
      }
      if (!mounted) return;
      setState(() => error = null);
      final session = Session(
        uri,
        nick,
        guestKey: invite?.key,
        lanSite: server?.site,
        pin: server?.pin ?? invite?.pin,
        communityPass: !permanent && online && sponsor
            ? accessPass!.document
            : null,
        hostKey: !permanent && online && !sponsor ? hostKey.text.trim() : null,
        station: permanent
            ? Station(
                stationFields.password.text,
                stationFields.admin.text.trim(),
                otp: stationFields.otp.text.trim(),
                device: defaultTargetPlatform == TargetPlatform.android
                    ? 'Android'
                    : 'Windows',
                mode: stationFields.mode,
                bindAdmin: stationFields.bindAdmin,
                takeover: stationFields.takeover,
                secret: stationFields.personal.text,
                recoveryCode: stationFields.code.text.trim(),
              )
            : null,
      );
      if (permanent) {
        final remember = stationFields.remember;
        session.station!.onAccepted = (password) async {
          final site = uri.origin;
          final ok =
              (!remember && !book.items.containsKey(site)) ||
              await book.update(
                site,
                nick: nick,
                password: remember ? password : null,
              );
          voice.options.lastStation = ok && remember ? site : '';
          await voice.save();
          return ok;
        };
      }
      stationFields.clearSecrets();
      hostKey.clear();
      if (canHost) {
        setState(() => _inRoom = true);
      }
      final reason = await Navigator.of(context).push<String>(
        roomRoute(
          (_) => RoomScreen(
            session: session,
            voiceStore: voice,
            releases: releases,
            onInputChanged: chooseInput,
            output: output,
            microphone: microphone,
            initialProfile: profile,
            input: input,
            inputLabel: inputs[input] ?? inputs.values.firstOrNull,
            onProfileChanged: chooseProfile,
          ),
        ),
      );
      if (mounted) {
        if (reason == null) {
          closeForm();
        } else {
          setState(() => error = reason);
        }
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = '启动失败，请检查体验包是否完整或端口是否被占用。');
    } finally {
      await server?.close();
      if (mounted) {
        setState(() {
          starting = false;
          _inRoom = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_inRoom) return ColoredBox(color: skin('background', dark));
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final origin = Uri.tryParse(link.text.trim());
    Invitation? parsed;
    if (!permanent && !hosting) {
      try {
        parsed = Invitation.parse(link.text);
      } on FormatException {
        /* Still editing. */
      }
    }
    final preview = parsed;
    final canProbe =
        online ||
        (!hosting &&
            origin?.scheme == 'https' &&
            origin!.host.isNotEmpty &&
            !origin.fragment.contains('&pin='));
    Widget form() => Container(
      padding: EdgeInsets.all(wide ? 26 : 18),
      decoration: BoxDecoration(
        color: skin('panel', raised),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: edge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: starting || checking
                      ? null
                      : () => setState(() {
                          permanent = !permanent;
                          stationFields.clearSecrets();
                          report = error = null;
                        }),
                  icon: permanent
                      ? const Icon(Icons.arrow_back)
                      : PackIcon('addServer'),
                  label: Text(permanent ? '返回临时房' : '常驻服务器'),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: starting ? null : closeForm,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (permanent)
            const Text(
              '连接常驻服务器',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            )
          else if (canHost)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('临时开房')),
                ButtonSegment(value: false, label: Text('加入临时房')),
              ],
              selected: {hosting},
              showSelectedIcon: false,
              onSelectionChanged: (choice) => setState(() {
                hosting = choice.first;
                report = null;
                error = null;
              }),
            )
          else
            const Text(
              '加入临时房',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
          const SizedBox(height: 22),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: '你的昵称',
              prefixIcon: PackIcon('profile'),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          if (permanent)
            StationForm(
              stationFields,
              book,
              name,
              submit: _enter,
              onMode: () => setState(() {}),
            )
          else ...[
            if (hosting) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('本地 / 局域网开房')),
                  ButtonSegment(value: true, label: Text('公网开房')),
                ],
                selected: {online},
                showSelectedIcon: false,
                onSelectionChanged: starting || checking || readingPass
                    ? null
                    : (selected) => setState(() {
                        scope = selected.first ? _Scope.online : _Scope.local;
                        hostKey.clear();
                        error = report = null;
                      }),
              ),
              if (!online)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('局域网开房'),
                  subtitle: Text(lan ? '允许同一局域网内的设备加入' : '仅限本机测试'),
                  value: lan,
                  onChanged: starting || checking
                      ? null
                      : (enabled) {
                          setState(() {
                            scope = enabled ? _Scope.lan : _Scope.local;
                            error = report = null;
                          });
                          if (enabled) refreshNetworks();
                        },
                ),
              const SizedBox(height: 16),
            ],
            if (online) ...[
              VoxPicker<bool>(
                initialValue: sponsor,
                decoration: const InputDecoration(
                  labelText: '选择协调站',
                  prefixIcon: Icon(Icons.public),
                ),
                items: const [
                  DropdownMenuItem(value: false, child: Text('自建协调站')),
                  DropdownMenuItem(value: true, child: Text(communityName)),
                ],
                onChanged: starting || checking || readingPass
                    ? null
                    : (v) {
                        if (v == null || v == sponsor) return;
                        setState(() {
                          sponsor = v;
                          hostKey.clear();
                          publicAddress.text = sponsor ? communitySite : '';
                          error = report = null;
                        });
                        if (sponsor) unawaited(managePass('load'));
                      },
              ),
              const SizedBox(height: 12),
            ],
            if (hosting && lan)
              Row(
                children: [
                  Expanded(
                    child: VoxPicker<String>(
                      key: ValueKey(address),
                      initialValue: address,
                      decoration: const InputDecoration(
                        labelText: '局域网网卡',
                        prefixIcon: Icon(Icons.wifi),
                      ),
                      hint: Text(scanning ? '正在读取网卡…' : '请连接局域网'),
                      items: [
                        for (final n in networks.entries)
                          DropdownMenuItem(
                            value: n.key,
                            child: Text(
                              n.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: starting || scanning
                          ? null
                          : (value) => setState(() => address = value),
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新网卡',
                    onPressed: starting || scanning ? null : refreshNetworks,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              )
            else
              TextField(
                key: ValueKey(
                  online
                      ? 'public'
                      : hosting
                      ? 'local'
                      : 'join',
                ),
                readOnly: online && sponsor,
                controller: online
                    ? publicAddress
                    : hosting
                    ? site
                    : link,
                onChanged: (_) => setState(() {
                  if (online) hostKey.clear();
                  error = null;
                  report = null;
                }),
                onSubmitted: (_) => _enter(),
                decoration: InputDecoration(
                  labelText: online
                      ? '协调站地址（HTTPS）'
                      : hosting
                      ? '本机服务地址'
                      : '完整邀请链接',
                  prefixIcon: PackIcon(
                    hosting ? 'addServer' : 'joinRoom',
                    fallbackIcon: hosting ? Icons.dns_outlined : Icons.link,
                  ),
                  hintText: hosting
                      ? online
                            ? 'https://voice.example.com'
                            : 'http://127.0.0.1:8787'
                      : 'https://…/#invite=…',
                ),
              ),
            const SizedBox(height: 9),
            Text(
              hosting && lan
                  ? '房主在内最多 $temporaryRoomCapacity 人。选择与手机同网的地址。开房时仅向该子网开放加密信令，结束后自动关闭。'
                  : online
                  ? sponsor
                        ? '公益开房 · 最多 $temporaryRoomCapacity 人直连（含房主），上限 8 小时，独处 20 分钟后关闭。每个公网 IP 最多同时 2 间，10 分钟内最多 6 次。'
                        : '只填写你信任的协调站。私人开房密钥仅用于创建临时房，不会写入邀请链接。'
                  : hosting
                  ? '最多 $temporaryRoomCapacity 人（含房主），默认仅限本机。同一 Wi-Fi 打开局域网开房，跨网选公网开房。'
                  : origin != null &&
                        Invitation.localOnly(origin.host) &&
                        !canHost
                  ? '这是电脑的本机地址，请改用局域网邀请。'
                  : origin != null && origin.host.isNotEmpty
                  ? '将连接到 ${preview?.site.origin ?? origin.host}，请确认你信任该站点。'
                  : communityJoinHint,
              style: const TextStyle(color: soft, fontSize: 13),
            ),
            if (!permanent &&
                !hosting &&
                !kIsWeb &&
                defaultTargetPlatform == TargetPlatform.android)
              TextButton.icon(
                onPressed: _scanInvite,
                icon: const PackIcon(
                  'qr',
                  fallbackIcon: Icons.qr_code_scanner_rounded,
                ),
                label: const Text('扫码加入'),
              ),
            if (preview != null &&
                (canHost || !Invitation.localOnly(preview.site.host)))
              _Preview(invite: preview, key: ObjectKey(link.text)),
            if (!permanent &&
                !hosting &&
                RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(link.text.trim()))
              TextButton.icon(
                icon: const Icon(Icons.public),
                label: const Text(communityJoinAction),
                onPressed: () =>
                    setState(() => link.text = communityInvite(link.text)),
              ),
            if (online && sponsor) ...[
              const SizedBox(height: 12),
              Text(
                readingPass
                    ? '正在读取凭据…'
                    : accessPass == null
                    ? '房主需导入有效的 .voxpass 文件，访客凭邀请加入。'
                    : '已验证公益凭据 · 有效至 ${accessPass!.expiryLabel}',
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: readingPass ? null : () => managePass('import'),
                    icon: const Icon(Icons.file_open),
                    label: const Text('导入凭据'),
                  ),
                  if (accessPass != null)
                    TextButton(
                      onPressed: readingPass
                          ? null
                          : () => managePass('remove'),
                      child: const Text('移除凭据'),
                    ),
                ],
              ),
            ],
            if (online && !sponsor) ...[
              const SizedBox(height: 12),
              TextField(
                controller: hostKey,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: '私人开房密钥',
                  hintText: '初始密钥见 host.key，修改后请用新密钥',
                  prefixIcon: Icon(Icons.key),
                ),
                onSubmitted: (_) => _enter(),
              ),
            ],
            if (canProbe) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: checking || starting ? null : checkNode,
                  icon: const Icon(Icons.network_check),
                  label: Text(checking ? '正在检测…' : '检测公网连接'),
                ),
              ),
              if (report != null)
                Text(
                  report!,
                  style: const TextStyle(color: soft, fontSize: 13),
                ),
            ],
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: microphone,
            onChanged: (v) {
              setState(() => microphone = v);
              voice.options.microphone = v;
              unawaited(saveVoice());
            },
            title: const Text('使用麦克风'),
            subtitle: Text(microphone ? '入房时保持静音' : '仅收听，不申请录音权限'),
          ),
          if (!canHost && microphone) ProfilePicker(profile, chooseProfile),
          if (defaultTargetPlatform == TargetPlatform.android)
            AndroidRoutePicker(output, voice.options.androidRoute, (v) {
              setState(() => voice.options.androidRoute = v);
              unawaited(saveVoice());
            }),
          if (canHost) OutputPicker(output),
          if (canHost && microphone) ...[
            Row(
              children: [
                Expanded(
                  child: VoxPicker<String>(
                    key: ValueKey(input),
                    initialValue: input,
                    decoration: const InputDecoration(
                      labelText: '输入设备',
                      prefixIcon: PackIcon('input', size: 20),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(
                          '自动 · ${inputs.values.firstOrNull ?? "首个麦克风"}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final d in inputs.entries)
                        DropdownMenuItem(
                          value: d.key,
                          child: Text(d.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: loading
                        ? null
                        : (v) => chooseInput(v ?? '', inputs[v] ?? ''),
                  ),
                ),
                IconButton(
                  tooltip: '刷新麦克风',
                  onPressed: loading ? null : refreshInputs,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (inputWarning != null)
              Text(inputWarning!, style: const TextStyle(color: soft)),
            const SizedBox(height: 14),
            ProfilePicker(profile, chooseProfile),
            const SizedBox(height: 14),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                error!,
                style: const TextStyle(color: Color(0xffffb3a9)),
              ),
            ),
          FilledButton.icon(
            onPressed: starting || checking ? null : _enter,
            icon: PackIcon(
              !permanent && hosting ? 'createRoom' : 'connect',
              fallbackIcon: !permanent && hosting
                  ? Icons.add
                  : Icons.headphones,
              tint: true,
            ),
            label: Text(
              starting
                  ? '正在启动…'
                  : permanent
                  ? stationFields.mode == 'recover'
                        ? '重置密码'
                        : '连接服务器'
                  : hosting
                  ? lan
                        ? '创建局域网房间'
                        : online
                        ? '创建公网房间'
                        : '创建临时房间'
                  : '申请加入',
            ),
          ),
          const SizedBox(height: 16),
          Text(
            permanent
                ? '语音由服务器转发，文字按服务器设置保留。\n请只连接信任的服务器。'
                : '仅直连 · 成员可能看到彼此的公网 IP。\n不使用中继，部分网络可能无法互通。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.55, color: soft),
          ),
        ],
      ),
    );
    final home = ChatHome(
      updates: showUpdates,
      book: book,
      open: open,
      select: choose,
      host: canHost,
      nickname: name.text,
      remove: forget,
    );
    return PopScope(
      canPop: !formOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !starting) closeForm();
      },
      child: Stack(
        children: [
          if (!formOpen)
            home
          else
            ExcludeSemantics(child: IgnorePointer(child: home)),
          if (formOpen) ...[
            ModalBarrier(
              color: Colors.black54,
              dismissible: !starting,
              onDismiss: closeForm,
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    wide ? 18 : 8,
                    16,
                    wide ? 18 : 8,
                    16 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 506),
                    child: Material(color: Colors.transparent, child: form()),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Preview extends StatefulWidget {
  const _Preview({super.key, required this.invite});
  final Invitation invite;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  String? description;
  bool busy = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                final result = await previewInvitation(widget.invite);
                if (mounted) {
                  setState(() {
                    description = result;
                    busy = false;
                  });
                }
              },
        icon: const Icon(Icons.visibility_outlined, size: 18),
        label: Text(busy ? '正在查询…' : '查看房间预览'),
      ),
      if (description != null)
        Text(description!, style: const TextStyle(color: soft, height: 1.6)),
    ],
  );
}
