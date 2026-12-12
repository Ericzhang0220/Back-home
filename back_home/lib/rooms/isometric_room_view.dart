import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:three_js/three_js.dart' as three;

import 'furniture_models.dart';
import 'candle_motion.dart';
import 'outdoor_landscape.dart';
import 'ios_room_gesture_policy.dart';
import 'room_camera_focus.dart';
import 'room_camera_collision.dart';
import 'room_light_control.dart';
import 'room_render_budget.dart';
import 'room_placement.dart';
import 'room_state.dart';
import 'sky_dome.dart';
import 'sky_moon.dart';
import 'sky_stars.dart';
import 'sky_sun.dart';
import 'sky_weather.dart';
import 'window_desk_furniture.dart';

enum _RoomTapTarget { desk, bed, radio, window, lightSwitch }

typedef _CameraViewState = ({
  three.Vector3 panOffset,
  double yaw,
  double pitch,
  double zoom,
});

/// Converts the room camera's portrait-friendly vertical FOV for a viewport,
/// capping the resulting horizontal FOV so wide screens do not become a
/// distorted ultra-wide lens.
double roomVerticalFovForAspect(
  double baseVerticalFov,
  double aspect, {
  double maxHorizontalFov = 82,
}) {
  final safeAspect = aspect.clamp(0.1, 10.0).toDouble();
  final verticalRadians = baseVerticalFov * math.pi / 180;
  final horizontalRadians =
      2 * math.atan(math.tan(verticalRadians / 2) * safeAspect);
  final maxHorizontalRadians = maxHorizontalFov * math.pi / 180;
  if (horizontalRadians <= maxHorizontalRadians) {
    return baseVerticalFov;
  }
  return 2 *
      math.atan(math.tan(maxHorizontalRadians / 2) / safeAspect) *
      180 /
      math.pi;
}

/// Converts a local clock value into the room sky's normalized 24-hour time.
/// Seconds and milliseconds are retained so celestial motion stays continuous.
double skyTimeOfDayForDateTime(DateTime dateTime) {
  final seconds =
      dateTime.hour * 3600 +
      dateTime.minute * 60 +
      dateTime.second +
      dateTime.millisecond / 1000;
  return seconds / Duration.secondsPerDay;
}

/// Position along the east-to-west celestial arc. Sunrise is at `0.25`, noon
/// at `0.5`, sunset at `0.75`; the moon follows the same arc twelve hours later.
({double horizontal, double altitude}) skyCelestialArc(
  double timeOfDay, {
  bool moon = false,
}) {
  final normalized = (timeOfDay % 1.0 + 1.0) % 1.0;
  final angle = (normalized - 0.25) * 2 * math.pi + (moon ? math.pi : 0);
  return (horizontal: math.cos(angle), altitude: math.sin(angle));
}

/// A stable pseudo-random star field: natural-looking placement without stars
/// jumping to new coordinates whenever the live atmosphere refreshes.
List<({double x, double y, double radius, double opacity})> seededSkyStars(
  int count, {
  int seed = 0x57A25,
}) {
  final random = math.Random(seed);
  return List.generate(count, (_) {
    final brightness = random.nextDouble();
    return (
      x: random.nextDouble(),
      y: random.nextDouble(),
      radius: 0.055 + brightness * brightness * 0.16,
      opacity: 0.42 + brightness * 0.58,
    );
  });
}

/// Wraps free-look headings without restricting turns back toward the room.
double normalizeRoomCameraYaw(double yaw) {
  final twoPi = 2 * math.pi;
  return (yaw % twoPi + twoPi) % twoPi;
}

class IsometricRoomView extends StatefulWidget {
  const IsometricRoomView({
    super.key,
    required this.controller,
    required this.isActive,
    this.deskFocused = false,
    this.nightMode = false,
    this.outsideView = false,
    this.onTapDesk,
    this.onTapBed,
    this.onTapRadio,
    this.onTapWindow,
    this.onDoubleTapRoom,
    this.skyWeather = SkyWeather.clear,
    this.skyCloudCover,
    this.skyTimeOfDay,
    this.outdoorEnvironment = OutdoorEnvironment.island,
    this.cameraZoom = 1,
    this.cameraRotateSensitivity = 1,
    this.showFurnitureColliders = false,
    this.canMoveFurniture = false,
    this.gesturesEnabled = true,
    this.onSelectedScreenPositionChanged,
    this.rotateSelectedWithDrag = false,
    this.onRotateSelectedBy,
    this.placementViewRevision = 0,
  });

  /// Allows widget tests to exercise the room UI without opening a GL context.
  static bool rendererEnabled = true;

  /// Preview tooling only: overrides the heading the outside view opens at.
  @visibleForTesting
  static ({double yaw, double pitch})? debugOutsideLook;

  final RoomEditorController controller;
  final bool isActive;
  final bool deskFocused;
  final bool nightMode;

  /// Looks from the window ledge just inside the glass, with full free-look.
  final bool outsideView;
  final VoidCallback? onTapDesk;
  final VoidCallback? onTapBed;

  /// Fired when the radio on the desk is tapped — used to open the music picker.
  final VoidCallback? onTapRadio;
  final VoidCallback? onTapWindow;
  final VoidCallback? onDoubleTapRoom;

  /// Weather shown through the window.
  final SkyWeather skyWeather;

  /// Actual sky fraction in Auto, or null to use the manual preset.
  final double? skyCloudCover;

  /// Time of day for the sky as a fraction of the day in `[0, 1)` (0 = midnight,
  /// 0.25 = sunrise, 0.5 = noon, 0.75 = sunset). When null the real clock is used.
  final double? skyTimeOfDay;

  /// Scenery beyond the window.
  final OutdoorEnvironment outdoorEnvironment;
  final double cameraZoom;
  final double cameraRotateSensitivity;
  final bool showFurnitureColliders;

  /// Enables the room editor's drag-to-move furniture interactions.
  final bool canMoveFurniture;

  /// Suspends scene input while a room overlay owns the interaction.
  final bool gesturesEnabled;

  /// Reports the selected furniture's screen position within this view.
  final ValueChanged<Offset?>? onSelectedScreenPositionChanged;

  /// When true, dragging the selected furniture rotates it instead of moving it.
  final bool rotateSelectedWithDrag;
  final ValueChanged<double>? onRotateSelectedBy;
  final int placementViewRevision;

  @override
  State<IsometricRoomView> createState() => _IsometricRoomViewState();
}

class _IsometricRoomViewState extends State<IsometricRoomView> {
  static const Duration _sceneWarmupDelay = Duration(milliseconds: 350);
  static const Color _windowFrameColor = Color(0xFF4C392F);

  // --- Centered 360° free-look camera (main view) -------------------------
  // The main view stands in the middle of the room and turns a full 360°.
  // >>> Tweak these to change the feel of the centered camera <<<
  static const double _cameraTiltStartThreshold =
      10; // px dead-zone before a drag becomes a turn
  static const double _cameraTiltHeldThreshold =
      22; // px dead-zone once the finger has been held still
  static const double _tiltLiftJitter =
      9; // px a lifting finger may roll without turning the camera
  static const Duration _tiltRestDuration = Duration(milliseconds: 140);
  static const double _yawSensitivity =
      0.008; // radians turned per pixel dragged
  static const double _pitchSensitivity =
      0.006; // vertical aim units per pixel dragged
  static const double _eyeHeight = 1.9; // camera height at the room centre
  static const double _lookPitch =
      -0.22; // vertical aim (negative = look slightly down)
  static const double _minLookPitch = -1.2;
  static const double _maxLookPitch = 0.75;
  static const double _mainFov = 64; // field of view for the centred view
  static const double _focusFov =
      42; // field of view in the desk/night focus views
  static const double _minFov =
      20; // pinch-zoom field-of-view clamp (zoomed in)
  static const double _maxFov =
      112; // pinch-zoom field-of-view clamp (0.5x ultra-wide)
  static const double _wallCornerSealSize = 0.08;
  static const double _wallCornerSealInset = 0.22;

  three.ThreeJS? _threeJs;
  late final three.PerspectiveCamera _camera;

  final Map<String, _SceneFurniture> _sceneFurniture = {};
  final Map<String, three.Mesh> _furnitureColliderMeshes = {};
  three.Mesh? _cameraColliderMesh;
  three.Line? _debugCenterRay;
  final three.Raycaster _raycaster = three.Raycaster();
  RoomCameraCollisionWorld? _cameraCollisionWorld;
  final List<RoomPlacementBox> _roomShellCollisionBoxes = [];
  final three.Vector2 _pointer = three.Vector2.zero();
  final three.Plane _dragPlane = three.Plane();
  final three.Vector3 _dragIntersection = three.Vector3.zero();
  final three.Vector3 _dragOffset = three.Vector3.zero();
  final List<three.Object3D> _roomTapTargets = [];
  three.BoundingBox? _windowBounds;
  three.Group? _skyGroup;
  // Built once and relit in place; only the sky group rebuilds on refresh.
  OutdoorScene? _landscape;
  OutdoorEnvironment? _landscapeEnvironment;
  SkySun? _skySun;
  SkyStars? _skyStars;
  SkyMoon? _skyMoon;
  final three.Vector3 _moonFacing = three.Vector3();
  _SkyLook? _activeSkyLook;
  final _candleMotion = CandleMotion();
  three.Object3D? _candleFlame;
  final _flameWorld = three.Vector3();
  three.PointLight? _candleLight;
  three.AmbientLight? _roomAmbient;
  three.HemisphereLight? _roomHemisphere;
  three.DirectionalLight? _daylight;
  three.Mesh? _ceilingBulb;
  final _electricLamps = <String, three.PointLight>{};
  final _lightRockers = <String, three.Mesh>{};
  OverlayEntry? _lightControlEntry;
  final _renderBudget = RoomRenderBudget();
  late final AppLifecycleListener _renderLifecycle;
  bool _appResumed = true;
  bool _routeVisible = true;

  bool get _renderActive => widget.isActive && _appResumed && _routeVisible;
  bool get _cameraMoving =>
      !_cameraPosed ||
      _activePointers.isNotEmpty ||
      _camera.position.distanceToSquared(_cameraTargetPos) > 1e-8 ||
      (_currentCameraYaw - _cameraYaw).abs() > 0.0001 ||
      (_currentCameraPitch - _cameraPitch).abs() > 0.0001 ||
      (_currentZoom - _zoom).abs() > 0.0001 ||
      (_cameraCurrentBaseFov - _cameraTargetBaseFov).abs() > 0.0001;

  final List<three.Group> _skyCloudGroups = [];
  final List<three.Mesh> _skyRainDrops = [];
  double _liveSkyUpdateElapsed = 0;
  Timer? _skyClockTimer; // refreshes the sky in "Live" (real-clock) time mode

  Timer? _sceneStartTimer;
  Timer? _pendingRoomTapTimer;
  bool _sceneReady = false;
  bool _sceneRequested = false;
  bool _threeConfigured = false;
  bool _pointerEventsAttached = false;
  String? _activeDragItemId;
  GridPoint? _dragPreviewOrigin;
  bool _dragPreviewValid = true;
  _RoomTapTarget? _pendingTapTarget;
  // Preserve the touched surface point through the delayed tap and camera move.
  three.Vector3? _pendingTapAnchor;
  String? _pendingFocusIdentity;
  three.Vector3? _focusAnchor;
  final _focusShortcuts = RoomFocusShortcutTracker();
  String? _pendingFurnitureTapItemId;
  String? _lastFurnitureTapId;
  Duration? _lastFurnitureTapTime;
  Offset? _lastFurnitureTapPosition;
  final Stopwatch _pointerClock = Stopwatch()..start();
  Duration _pointerDownTime = Duration.zero;
  double _pointerDownX = 0;
  double _pointerDownY = 0;
  double _pointerLastX = 0;
  double _pointerLastY = 0;
  bool _cameraTiltCandidate = false;
  bool _cameraTiltActive = false;
  Offset? _lastSelectedScreenPosition;
  String? _activeRotationItemId;
  double _rotationDragLastX = 0;
  double _cameraYaw =
      0; // horizontal look angle (radians); 0 = facing the far wall
  double _cameraPitch = _lookPitch;
  double _currentCameraYaw = 0;
  double _currentCameraPitch = _lookPitch;
  _CameraViewState? _preNightCameraState;
  _CameraViewState? _preDeskCameraState;
  _CameraViewState? _preOutsideCameraState;
  double _yawAtDragStart = 0;
  // Where the finger last came to rest during a camera drag, and the heading
  // at that moment. Lifting a finger rolls the contact point a few pixels;
  // that roll is undone on release instead of turning the camera.
  Offset _tiltRestPosition = Offset.zero;
  Duration _tiltRestTime = Duration.zero;
  double _tiltRestYaw = 0;
  double _tiltRestPitch = 0;
  final Stopwatch _tiltClock = Stopwatch()..start();
  double _pitchAtDragStart = _lookPitch;
  double _cameraTiltPointerStartX = 0;
  double _cameraTiltPointerStartY = 0;
  // Desk/window taps seed a free camera position once, rather than holding
  // the camera at that destination on every resize, zoom or drag.
  bool _cameraShortcutPending = true;

  // Smooth camera motion + pinch zoom. The camera eases toward these targets
  // every frame instead of snapping; _zoom drives the field of view.
  final three.Vector3 _cameraTargetPos = three.Vector3.zero();
  final three.Vector3 _cameraTargetLook = three.Vector3.zero();
  final three.Vector3 _cameraCurrentLook = three.Vector3.zero();
  bool _cameraPosed = false;
  Size? _layoutViewportSize;
  bool _viewportSyncScheduled = false;
  double _viewportAspect = 1;
  double _zoom = 1.0;
  double _currentZoom = 1.0;
  double _cameraTargetBaseFov = _mainFov;
  double _cameraCurrentBaseFov = _mainFov;
  final Set<int> _activePointers = <int>{};
  final Map<int, Offset> _activePointerPositions = <int, Offset>{};
  bool _multiTouchSequenceActive = false;
  final three.Vector3 _cameraPanOffset = three.Vector3.zero();
  Offset? _lastPanCentroid;
  // Mesh-level world-space bounds for the imported sectional. Keeping these
  // separate preserves its open center and detached ottoman.
  final List<
    ({
      double centerX,
      double centerZ,
      double halfWidth,
      double halfDepth,
      double minY,
      double maxY,
    })
  >
  _sofaColliders = [];
  final List<three.Mesh> _sofaColliderMeshes = [];

  // Zoom works like a camera lens: 1x is the normal view, 0.5x is the
  // ultra-wide (half the focal length, as in the iPhone camera app).
  static const double _minZoom = 0.5;
  static const double _maxZoom = 1.8;
  static const double _zoomInStep = 1.06;
  static const double _zoomOutStep = 0.94;
  static const double _cameraPanUnitsPerPixel = 0.0075;
  static const double _cameraHeightPanUnitsPerPixel = 0.006;
  static const double _minCameraHeightOffset = -0.9;
  static const double _maxCameraHeightOffset = 2.8;
  static const double _cameraPanWallPaddingX = 0.4;
  static const double _cameraPanWallPaddingZ = 0.5;
  // How close the camera can get to furniture before it's blocked (world units).
  static const double _cameraColliderRadius = 0.22;
  // Furniture collider heights. These drive both camera collision and the
  // translucent debug overlays, so visualized clearance matches behavior.
  static const double _sofaColliderHeightLimit = 1.25;
  static const double _debugCenterRayLength = 20.0;
  // Higher = snappier camera transitions (eases ~this fraction per second).
  static const double _cameraLerpSpeed = 7.0;
  static const double _bedFocusCameraLerpSpeed = 2.0;
  static const double _zoomLerpSpeed = 9.0;
  static const double _rotationLerpSpeed = 9.0;
  static const double _rotationDragDegreesPerPixel = 0.12;
  // Main-room taps wait this long before firing so a second tap can reveal
  // chrome instead of opening an interactable. Tune this for double-tap feel.
  static const Duration _roomTapDoubleTapDebounce = Duration(milliseconds: 300);

  bool get _isPinching => _activePointers.length >= 2;
  bool get _isCameraPanning => _activePointers.length >= 3;
  bool get _isCameraHeightPanning => _activePointers.length >= 4;
  int get _cameraPanPointerCount => _isCameraHeightPanning ? 4 : 3;
  bool get _delaysRoomTapActions =>
      !widget.canMoveFurniture && !widget.nightMode;

  @override
  void initState() {
    super.initState();
    _appResumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _renderLifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _appResumed = state == AppLifecycleState.resumed;
        _syncSceneVisibility();
        _syncSkyClock();
      },
    );
    if (widget.canMoveFurniture) _applyViewPose(widget.controller.viewPose);
    IosRoomGesturePolicy.setActive(this, widget.isActive);
    widget.controller.addListener(_handleControllerChanged);
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        _scheduleSceneBootstrap();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = TickerMode.valuesOf(context).enabled;
    _syncSceneVisibility();
    _syncSkyClock();
  }

  @override
  void didUpdateWidget(covariant IsometricRoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.placementViewRevision != widget.placementViewRevision) {
      _frameNewFurniture();
    }
    if (oldWidget.gesturesEnabled && !widget.gesturesEnabled) {
      _cancelPointerSequence();
    }

    if (widget.isActive != oldWidget.isActive) {
      IosRoomGesturePolicy.setActive(this, widget.isActive);
    }

    final focusChanged =
        widget.deskFocused != oldWidget.deskFocused ||
        widget.nightMode != oldWidget.nightMode ||
        widget.outsideView != oldWidget.outsideView;
    if (focusChanged && _threeConfigured && _threeJs != null) {
      _cancelPendingRoomTap();
      final enteringNight = widget.nightMode && !oldWidget.nightMode;
      final leavingNight = !widget.nightMode && oldWidget.nightMode;
      final enteringDesk = widget.deskFocused && !oldWidget.deskFocused;
      final leavingDesk = !widget.deskFocused && oldWidget.deskFocused;
      final enteringOutside = widget.outsideView && !oldWidget.outsideView;
      final leavingOutside = !widget.outsideView && oldWidget.outsideView;
      if (enteringOutside) {
        _preOutsideCameraState = _captureCameraViewState();
        _resetFocusedCameraState();
      } else if (enteringNight) {
        _preNightCameraState = _captureCameraViewState();
        _resetFocusedCameraState();
      } else if (enteringDesk) {
        _preDeskCameraState = _captureCameraViewState();
        _resetFocusedCameraState();
      } else if (leavingOutside && _preOutsideCameraState != null) {
        _restoreCameraViewState(_preOutsideCameraState!);
        _preOutsideCameraState = null;
      } else if (leavingNight && _preNightCameraState != null) {
        _restoreCameraViewState(_preNightCameraState!);
        _preNightCameraState = null;
      } else if (leavingDesk && _preDeskCameraState != null) {
        _restoreCameraViewState(_preDeskCameraState!);
        _preDeskCameraState = null;
      } else {
        _resetFocusedCameraState();
      }
      _cameraShortcutPending = enteringDesk || enteringOutside || enteringNight;
      _lastPanCentroid = null;
      _configureCamera(_currentViewportSize());
    }

    if (_threeConfigured &&
        _threeJs != null &&
        (widget.skyWeather != oldWidget.skyWeather ||
            widget.skyCloudCover != oldWidget.skyCloudCover ||
            widget.skyTimeOfDay != oldWidget.skyTimeOfDay ||
            widget.outdoorEnvironment != oldWidget.outdoorEnvironment)) {
      _rebuildSky();
    }
    if (_threeConfigured &&
        _threeJs != null &&
        widget.cameraZoom != oldWidget.cameraZoom) {
      _refreshCamera();
    }
    if (_sceneReady &&
        widget.showFurnitureColliders != oldWidget.showFurnitureColliders) {
      _syncColliderVisibility();
    }
    _syncSkyClock();

    if (widget.isActive == oldWidget.isActive) {
      return;
    }

    _syncSceneVisibility();

    if (widget.isActive) {
      if (!_sceneRequested) {
        _scheduleSceneBootstrap();
      }
      return;
    }

    if (!_sceneReady) {
      _sceneStartTimer?.cancel();
      _sceneStartTimer = null;
    }
  }

  void _applyViewPose(RoomViewPose pose) {
    _cameraPanOffset.setValues(pose.x, pose.y - _eyeHeight, pose.z);
    _cameraYaw = _currentCameraYaw = normalizeRoomCameraYaw(pose.yaw);
    _cameraPitch = _currentCameraPitch = pose.pitch
        .clamp(_minLookPitch, _maxLookPitch)
        .toDouble();
  }

  void _rememberViewPose() {
    widget.controller.viewPose = (
      x: _camera.position.x,
      y: _camera.position.y,
      z: _camera.position.z,
      yaw: _currentCameraYaw,
      pitch: _currentCameraPitch,
    );
  }

  void _frameNewFurniture() {
    _applyViewPose(widget.controller.viewPose);
    if (_threeConfigured) _configureCamera(_currentViewportSize());
  }

  _CameraViewState _captureCameraViewState() => (
    panOffset: three.Vector3(
      _camera.position.x,
      _camera.position.y - _eyeHeight,
      _camera.position.z,
    ),
    yaw: _currentCameraYaw,
    pitch: _currentCameraPitch,
    zoom: _currentZoom,
  );

  void _restoreCameraViewState(_CameraViewState state) {
    _cameraPanOffset.setFrom(state.panOffset);
    _cameraYaw = state.yaw;
    _cameraPitch = state.pitch;
    _zoom = state.zoom;
  }

  void _resetFocusedCameraState() {
    _zoom = 1.0;
    _currentZoom = 1.0;
    _cameraPanOffset.setValues(0, 0, 0);
  }

  @override
  void dispose() {
    IosRoomGesturePolicy.setActive(this, false);
    _renderLifecycle.dispose();
    _sceneStartTimer?.cancel();
    _skyClockTimer?.cancel();
    _pendingRoomTapTimer?.cancel();
    _dismissLightControl();
    widget.controller.removeListener(_handleControllerChanged);
    if (_threeConfigured && _threeJs != null) {
      _detachPointerEvents();
      _threeJs!.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _scheduleViewportSync(constraints.biggest);
        return DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF191513), Color(0xFF0D0B0A)],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_sceneRequested && _threeJs != null) _threeJs!.build(),
              IgnorePointer(
                ignoring: _sceneReady,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  opacity: _sceneReady ? 0 : 1,
                  child: const _RoomScenePlaceholder(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _scheduleViewportSync(Size size) {
    if (size.width <= 0 || size.height <= 0 || size == _layoutViewportSize) {
      return;
    }
    _layoutViewportSize = size;
    if (_viewportSyncScheduled) {
      return;
    }
    _viewportSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportSyncScheduled = false;
      if (!mounted || !_threeConfigured) {
        return;
      }
      _configureCamera(_currentViewportSize());
    });
  }

  Size _currentViewportSize() {
    final layoutSize = _layoutViewportSize;
    if (layoutSize != null && layoutSize.width > 0 && layoutSize.height > 0) {
      return layoutSize;
    }
    final threeJs = _threeJs;
    if (threeJs == null) {
      return const Size(1, 1);
    }
    return Size(
      threeJs.width <= 0 ? 1 : threeJs.width,
      threeJs.height <= 0 ? 1 : threeJs.height,
    );
  }

  Future<void> _setupScene() async {
    final threeJs = _threeJs;
    if (threeJs == null) {
      return;
    }

    final initialWidth = threeJs.width <= 0 ? 1.0 : threeJs.width;
    final initialHeight = threeJs.height <= 0 ? 1.0 : threeJs.height;
    _camera = three.PerspectiveCamera(
      42,
      initialWidth / initialHeight,
      0.08,
      80,
    );
    threeJs.camera = _camera;
    threeJs.scene = three.Scene();
    _threeConfigured = true;

    _dragPlane.setFromNormalAndCoplanarPoint(
      three.Vector3(0, 1, 0),
      three.Vector3.zero(),
    );

    _configureCamera(_currentViewportSize());
    _cameraColliderMesh = _createCameraColliderMesh()
      ..visible = widget.showFurnitureColliders;
    _updateCameraColliderMesh();
    threeJs.scene.add(_cameraColliderMesh!);
    _debugCenterRay = _createDebugCenterRay()
      ..visible = widget.showFurnitureColliders;
    threeJs.scene.add(_debugCenterRay!);
    // The custom render callback advances animation only for displayed frames.
    await _buildRoomShell();
    if (!mounted) {
      return;
    }
    _attachPointerEvents();
    _syncSceneWithController();
  }

  void _handleSetupComplete() {
    _sceneReady = true;
    _syncSceneVisibility();
    _syncSceneWithController();
    if (mounted) {
      setState(() {});
    }
  }

  void _handleControllerChanged() {
    _refreshCameraCollisions();
    _syncRoomLighting();
    if (_sceneReady) {
      _syncSceneWithController();
    }
    if (mounted) {
      setState(() {});
    }
  }

  RoomCameraCollisionWorld get _cameraCollisions =>
      _cameraCollisionWorld ??= _buildCameraCollisions();

  RoomCameraCollisionWorld _buildCameraCollisions() {
    final window = _windowBounds;
    return RoomCameraCollisionWorld(
      roomWidth: RoomEditorController.roomWidth * RoomEditorController.cellSize,
      roomDepth: RoomEditorController.roomDepth * RoomEditorController.cellSize,
      radius: _cameraColliderRadius,
      window: window,
      boxes: [
        ..._roomShellCollisionBoxes,
        ...widget.controller.cameraCollisionBoxes,
      ],
    );
  }

  void _refreshCameraCollisions() {
    _cameraCollisionWorld = _buildCameraCollisions();
    if (!_threeConfigured || !_cameraPosed) return;
    // A saved pose or newly placed furniture may already cover the eye.
    _camera.position.setFrom(
      _cameraCollisions.recoverPosition(_camera.position),
    );
    _configureCamera(_currentViewportSize());
  }

  void _handleResize(Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    _layoutViewportSize = size;
    _configureCamera(size);
  }

  void _configureCamera(Size size) {
    final safeWidth = size.width <= 0 ? 1.0 : size.width;
    final safeHeight = size.height <= 0 ? 1.0 : size.height;

    _viewportAspect = safeWidth / safeHeight;
    _camera.aspect = _viewportAspect;
    // Keep the entire near plane inside the collision radius at ultra-wide
    // zoom, including landscape corners when looking sideways at the glass.
    _camera.near = 0.08;
    _camera.far = widget.outdoorEnvironment == OutdoorEnvironment.city
        ? 240
        : 100;

    final roomDepth =
        RoomEditorController.roomDepth * RoomEditorController.cellSize;
    final farWallZ = -roomDepth / 2;

    final focused =
        widget.outsideView || widget.deskFocused || widget.nightMode;
    final baseFov = widget.outsideView
        ? 54.0
        : focused
        ? _focusFov
        : _mainFov;
    if (focused && _cameraShortcutPending) {
      final fallbackAnchor = widget.outsideView
          ? three.Vector3(1.0, 2.28, farWallZ + 0.22)
          : widget.nightMode
          ? three.Vector3(-0.5, 0.6, -3.4)
          : three.Vector3(1.0, 0.9, farWallZ + 0.48);
      final windowBounds = _windowBounds;
      final pose = widget.outsideView && windowBounds != null
          ? roomFocusPoseForWindow(
              eye: _cameraPosed
                  ? _camera.position
                  : three.Vector3(0, _eyeHeight, 0),
              point: _focusAnchor ?? fallbackAnchor,
              bounds: windowBounds,
            )
          : roomFocusPoseForPoint(
              eye: _cameraPosed
                  ? _camera.position
                  : three.Vector3(0, _eyeHeight, 0),
              point: _focusAnchor ?? fallbackAnchor,
              standDistance: widget.outsideView
                  ? 1.1
                  : widget.nightMode
                  ? 2.0
                  : 2.6,
              maxX:
                  RoomEditorController.roomWidth *
                      RoomEditorController.cellSize /
                      2 -
                  _cameraPanWallPaddingX,
              maxZ: roomDepth / 2 - _cameraPanWallPaddingZ,
              minEyeHeight: widget.nightMode ? 1.7 : 0.7,
            );
      _cameraPanOffset.setValues(
        pose.position.x,
        pose.position.y - _eyeHeight,
        pose.position.z,
      );
      _cameraYaw = normalizeRoomCameraYaw(pose.yaw);
      // Open the outside view looking down over the scenery rather than
      // level into the sky.
      _cameraPitch =
          (widget.outsideView ? pose.pitch - _outsideOpeningTilt : pose.pitch)
              .clamp(_minLookPitch, _maxLookPitch)
              .toDouble();
      final debugLook = IsometricRoomView.debugOutsideLook;
      if (widget.outsideView && debugLook != null) {
        _cameraYaw = normalizeRoomCameraYaw(debugLook.yaw);
        _cameraPitch = debugLook.pitch;
      }
      if (!_cameraPosed) {
        _currentCameraYaw = _cameraYaw;
        _currentCameraPitch = _cameraPitch;
      }
    }
    final requestedPos = three.Vector3(0, _eyeHeight, 0)..add(_cameraPanOffset);
    final basePos = _cameraPosed
        ? _cameraCollisions.move(_camera.position, requestedPos, slide: false)
        : _cameraCollisions.recoverPosition(requestedPos);
    _cameraPanOffset.setValues(basePos.x, basePos.y - _eyeHeight, basePos.z);
    final lookAt = three.Vector3(
      basePos.x + math.sin(_currentCameraYaw),
      basePos.y + _currentCameraPitch,
      basePos.z - math.cos(_currentCameraYaw),
    );
    _cameraShortcutPending = false;

    _cameraTargetBaseFov = baseFov;
    if (!_cameraPosed) {
      _cameraCurrentBaseFov = baseFov;
    }
    _applyCameraFov();
    _cameraTargetPos.setFrom(basePos);
    _cameraTargetLook.setFrom(lookAt);

    // First configuration snaps into place; later changes ease in (see
    // _animateCamera), so switching views glides instead of teleporting.
    if (!_cameraPosed) {
      _camera.position.setFrom(_cameraTargetPos);
      _cameraCurrentLook.setFrom(_cameraTargetLook);
      _camera.lookAt(_cameraCurrentLook);
      _cameraPosed = true;
      _rememberViewPose();
    }
  }

  void _animateCamera(double dt) {
    _animateSky(dt);
    _animateCandle(dt);
    if (!_cameraPosed) {
      return;
    }
    _updateCameraColliderMesh();
    _updateDebugCenterRay();
    final nextZoom = _lerpDouble(
      _currentZoom,
      _zoom,
      1 - math.exp(-dt * _zoomLerpSpeed),
    );
    final zoomSettled = (nextZoom - _zoom).abs() < 0.0001;
    _currentZoom = zoomSettled ? _zoom : nextZoom;
    final nextBaseFov = _lerpDouble(
      _cameraCurrentBaseFov,
      _cameraTargetBaseFov,
      1 - math.exp(-dt * _zoomLerpSpeed),
    );
    final fovSettled = (nextBaseFov - _cameraTargetBaseFov).abs() < 0.0001;
    _cameraCurrentBaseFov = fovSettled ? _cameraTargetBaseFov : nextBaseFov;
    _applyCameraFov();

    // Interpolate orientation as angles so transitions aim at the touched
    // point without a blended look-at point crossing through the moving eye.
    final targetYaw = _cameraYaw;
    final targetPitch = _cameraPitch;
    final rotationT = (1 - math.exp(-dt * _rotationLerpSpeed))
        .clamp(0.0, 1.0)
        .toDouble();
    final yawDelta = _shortestAngleDelta(_currentCameraYaw, targetYaw);
    final pitchDelta = targetPitch - _currentCameraPitch;
    final rotationSettled =
        yawDelta.abs() < 0.0001 && pitchDelta.abs() < 0.0001;
    _currentCameraYaw = rotationSettled
        ? normalizeRoomCameraYaw(targetYaw)
        : normalizeRoomCameraYaw(_currentCameraYaw + yawDelta * rotationT);
    _currentCameraPitch = rotationSettled
        ? targetPitch
        : _lerpDouble(_currentCameraPitch, targetPitch, rotationT);

    // Nothing to do once the camera has settled on its target.
    if (_camera.position.distanceToSquared(_cameraTargetPos) < 1e-8 &&
        rotationSettled &&
        zoomSettled &&
        fovSettled) {
      return;
    }
    final cameraLerpSpeed = widget.nightMode
        ? _bedFocusCameraLerpSpeed
        : _cameraLerpSpeed;
    final t = (1 - math.exp(-dt * cameraLerpSpeed)).clamp(0.0, 1.0).toDouble();
    final requestedPos = _camera.position.clone()..lerp(_cameraTargetPos, t);
    final safePos = _cameraCollisions.move(_camera.position, requestedPos);
    if (safePos.distanceToSquared(requestedPos) > 1e-8) {
      // Do not keep easing toward an unreachable point on the other side.
      _cameraTargetPos.setFrom(safePos);
      _cameraPanOffset.setValues(safePos.x, safePos.y - _eyeHeight, safePos.z);
    }
    _camera.position.setFrom(safePos);
    _lightControlEntry?.markNeedsBuild();
    _updateCameraColliderMesh();
    _cameraCurrentLook.setValues(
      _camera.position.x + math.sin(_currentCameraYaw),
      _camera.position.y + _currentCameraPitch,
      _camera.position.z - math.cos(_currentCameraYaw),
    );
    _camera.lookAt(_cameraCurrentLook);
    _rememberViewPose();
    _updateDebugCenterRay();
    _publishSelectedScreenPosition();
  }

  // Runs between frames: the next frame's render binds its own framebuffer.
  void _updateOutdoorReflection(double dt) {
    final threeJs = _threeJs;
    final landscape = _landscape;
    final sky = _skyGroup;
    final renderer = threeJs?.renderer;
    if (threeJs == null ||
        landscape == null ||
        sky == null ||
        renderer == null ||
        !widget.isActive) {
      return;
    }
    landscape.updateReflection(dt, renderer, threeJs.scene, _camera, [sky]);
  }

  /// The city's towers stand far beyond the usual depth of the moon, stars
  /// and clouds, so its sky sits further back (same apparent size and place)
  /// and the skyline passes in front of it. Stays inside the 80-unit far plane.
  double get _skyDepthScale =>
      widget.outdoorEnvironment == OutdoorEnvironment.city ? 1.57 : 1;

  /// How far below level the outside view opens: down over the island's
  /// valley, nearly level for the tall waterfall and skyline.
  double get _outsideOpeningTilt => switch (widget.outdoorEnvironment) {
    OutdoorEnvironment.island => 0.2,
    OutdoorEnvironment.forest => 0.16,
    OutdoorEnvironment.city => 0.14,
    OutdoorEnvironment.waterfall => 0.04,
  };

  void _applyCameraFov() {
    // FOV easing is a direct exponential blend, not a spring, so it cannot
    // overshoot the target zoom.
    final effectiveZoom = (_currentZoom * widget.cameraZoom)
        .clamp(_minZoom, _maxZoom)
        .toDouble();
    final aspectAdjustedFov = roomVerticalFovForAspect(
      _cameraCurrentBaseFov,
      _viewportAspect,
      maxHorizontalFov: widget.outsideView ? 60 : 82,
    );
    // Scale the focal length, not the angle, so 0.5x is a true ultra-wide.
    final halfAngle = aspectAdjustedFov * math.pi / 360;
    final zoomedFov =
        2 * math.atan(math.tan(halfAngle) / effectiveZoom) * 180 / math.pi;
    _camera.fov = zoomedFov.clamp(_minFov, _maxFov).toDouble();
    _camera.updateProjectionMatrix();
  }

  double _lerpDouble(double from, double to, double t) =>
      from + (to - from) * t.clamp(0.0, 1.0);

  double _shortestAngleDelta(double from, double to) {
    final twoPi = 2 * math.pi;
    return ((to - from + math.pi) % twoPi + twoPi) % twoPi - math.pi;
  }

  void _onZoom(dynamic event) {
    if (!widget.gesturesEnabled || _activePointers.length > 2) {
      return;
    }

    final delta = (event.deltaY as num).toDouble();
    if (delta == 0) {
      return;
    }
    _focusShortcuts.didNavigateManually();
    // Pinch apart (delta < 0) zooms in; pinch together (delta > 0) zooms out.
    final factor = delta < 0 ? _zoomInStep : _zoomOutStep;
    _zoom = (_zoom * factor).clamp(_minZoom, _maxZoom).toDouble();
    _refreshCamera();
  }

  void _cancelInteraction() {
    _activeDragItemId = null;
    _dragPreviewOrigin = null;
    _dragPreviewValid = true;
    _pendingTapTarget = null;
    _pendingTapAnchor = null;
    _pendingFocusIdentity = null;
    _pendingFurnitureTapItemId = null;
    _lastFurnitureTapId = null;
    _lastFurnitureTapTime = null;
    _lastFurnitureTapPosition = null;
    _activeRotationItemId = null;
    _cameraTiltCandidate = false;
    _cameraTiltActive = false;
    _lastPanCentroid = _isCameraPanning
        ? _pointerCentroid(minPointers: _cameraPanPointerCount)
        : null;
    _syncSceneWithController();
  }

  void _scheduleSceneBootstrap() {
    if (!IsometricRoomView.rendererEnabled ||
        !_renderActive ||
        _sceneRequested ||
        _sceneStartTimer != null) {
      return;
    }

    _sceneStartTimer = Timer(_sceneWarmupDelay, () {
      _sceneStartTimer = null;
      if (!mounted || !_renderActive || _sceneRequested) {
        return;
      }

      final threeJs = three.ThreeJS(
        settings: three.Settings(
          antialias: true,
          alpha: true,
          screenResolution: math.min(
            MediaQuery.devicePixelRatioOf(context),
            1.5,
          ),
          shadowMapType: three.PCFSoftShadowMap,
          // Fallback during setup; the closed sky dome covers the background
          // once the room scene is ready.
          clearColor: _hex(_windowFrameColor),
          clearAlpha: 1,
        ),
        setup: _setupScene,
        onSetupComplete: _handleSetupComplete,
        windowResizeUpdate: _handleResize,
        loadingWidget: const SizedBox.shrink(),
      );
      threeJs.pause = true;
      threeJs.customRenderer = (scene, camera, texture, [double? dt]) async {
        if (!_renderActive) return;
        final elapsed = _renderBudget.advance(
          dt ?? 0,
          interacting: _cameraMoving,
        );
        if (elapsed == null) return;
        _animateCamera(elapsed);
        await threeJs.render(scene, camera, texture, elapsed);
        if (mounted && _renderActive) _updateOutdoorReflection(elapsed);
      };
      threeJs.visible = _renderActive;
      _threeJs = threeJs;

      setState(() {
        _sceneRequested = true;
      });
    });
  }

  Future<void> _buildRoomShell() async {
    final roomWidth =
        RoomEditorController.roomWidth * RoomEditorController.cellSize;
    final roomDepth =
        RoomEditorController.roomDepth * RoomEditorController.cellSize;
    final scene = _threeJs!.scene;
    final pendantZ = -roomDepth / 2 + 3.1;
    const pendantX = 2.4;
    const pendantY = 3.55;

    final ambient = three.AmbientLight(0xe8d8c8, 0.3);
    _roomAmbient = ambient;
    scene.add(ambient);

    final hemi = three.HemisphereLight(0xf0deca, 0x2e221c, 0.44);
    hemi.position.setValues(0, 10, 0);
    _roomHemisphere = hemi;
    scene.add(hemi);

    _threeJs!.renderer!.shadowMap.autoUpdate = false;
    _threeJs!.renderer!.shadowMap.needsUpdate = true;
    final keyLight = three.DirectionalLight(0xffead0, 1.18);
    keyLight.position.setValues(-3.4, 7.2, 5.8);
    keyLight.castShadow = true;
    keyLight.target!.position.setValues(0, 0.2, -2.5);
    keyLight.shadow!.mapSize.setValues(4096, 4096);
    keyLight.shadow!.bias = -0.0008;
    keyLight.shadow!.normalBias = 0.02;
    // Keep the filter close to one texel so nearby shadows retain their shape.
    keyLight.shadow!.radius = 1;
    final shadowCamera = keyLight.shadow!.camera as three.OrthographicCamera;
    // Widened to cover the now-deeper room so shadows reach the far half.
    shadowCamera
      ..left = -10
      ..right = 10
      ..top = 11
      ..bottom = -11
      ..near = 0.5
      ..far = 34;
    shadowCamera.updateProjectionMatrix();
    _daylight = keyLight;
    scene.add(keyLight);
    scene.add(keyLight.target!);

    final warmLamp = three.PointLight(0xf3bea0, 0.72, 14, 2);
    warmLamp.position.setValues(pendantX, pendantY, pendantZ);
    _electricLamps['ceiling'] = warmLamp;
    scene.add(warmLamp);

    final architectureStart = scene.children.length;
    final platform = _box(
      width: roomWidth + 1.4,
      height: 0.36,
      depth: roomDepth + 1.2,
      color: const Color(0xFF453127),
      receiveShadow: true,
    )..position.setValues(0, -0.26, 0.3);
    scene.add(platform);

    final floor = _box(
      width: roomWidth,
      height: 0.12,
      depth: roomDepth,
      color: const Color(0xFF60483C),
      receiveShadow: true,
    )..position.setValues(0, -0.04, 0);
    scene.add(floor);

    for (var x = 0; x < RoomEditorController.roomWidth; x += 1) {
      final plank = _box(
        width: 0.9,
        height: 0.02,
        depth: roomDepth - 0.08,
        color: x.isEven ? const Color(0xFF6E5143) : const Color(0xFF5E463B),
        receiveShadow: true,
      )..position.setValues(-roomWidth / 2 + 0.5 + x.toDouble(), 0.03, 0);
      scene.add(plank);
    }

    await _yieldSceneStep();
    if (!mounted) {
      return;
    }

    // Back wall built around a window opening (x[-1.45, 3.45], y[1.0, 3.7]) so
    // the sky behind it is visible. Four segments frame the hole.
    final backWallZ = -roomDepth / 2 + 0.1;
    const backWallColor = Color(0xFFD4CCC2);
    for (final seg in const [
      (w: 3.55, h: 5.0, x: -3.225, y: 2.4), // left of window
      (w: 1.55, h: 5.0, x: 4.225, y: 2.4), // right of window
      (w: 4.9, h: 1.1, x: 1.0, y: 0.45), // below window
      (w: 4.9, h: 1.2, x: 1.0, y: 4.3), // above window
    ]) {
      scene.add(
        _box(
          width: seg.w,
          height: seg.h,
          depth: 0.22,
          color: backWallColor,
          receiveShadow: true,
        )..position.setValues(seg.x, seg.y, backWallZ),
      );
    }

    final leftWall = _box(
      width: 0.22,
      height: 5.0,
      depth: roomDepth,
      color: const Color(0xFFC8BDB2),
      receiveShadow: true,
    )..position.setValues(-roomWidth / 2 + 0.1, 2.4, 0);
    scene.add(leftWall);

    final rightWall = _box(
      width: 0.22,
      height: 5.0,
      depth: roomDepth,
      color: const Color(0xFFC1B5AA),
      receiveShadow: true,
    )..position.setValues(roomWidth / 2 - 0.1, 2.4, 0);
    scene.add(rightWall);

    // The near end used to be the open cutaway. Now the camera stands inside the
    // room, so close it off with a front wall and a ceiling for the 360° view.
    final frontWall = _box(
      width: roomWidth,
      height: 5.0,
      depth: 0.22,
      color: const Color(0xFFCBC0B5),
      receiveShadow: true,
    )..position.setValues(0, 2.4, roomDepth / 2 - 0.1);
    scene.add(frontWall);
    _addWallCornerSeals(scene, roomWidth, roomDepth);

    // castShadow:false so the ceiling does not block the key light's floor
    // shadows; its underside is still lit by ambient + the warm point lamp.
    final ceiling = _box(
      width: roomWidth,
      height: 0.2,
      depth: roomDepth,
      color: const Color(0xFFCBC0B5),
      castShadow: false,
      receiveShadow: false,
    )..position.setValues(0, 4.9, 0);
    scene.add(ceiling);
    _roomShellCollisionBoxes
      ..clear()
      ..addAll([
        for (final object in scene.children.skip(architectureStart))
          ...roomPlacementBoxesForObject(object),
      ]);

    final fixedFurnitureStart = scene.children.length;
    _addSlopedCeilingDetails(scene, roomDepth);

    await _yieldSceneStep();
    if (!mounted) {
      return;
    }

    const frameWidth = 4.9;
    const frameHeight = 2.7;
    const frameThickness = 0.16;
    final frameZ = -roomDepth / 2 + 0.18;
    for (final bar in const [
      (w: frameWidth, h: frameThickness, x: 1.0, y: 1.08),
      (w: frameWidth, h: frameThickness, x: 1.0, y: 3.62),
      (w: frameThickness, h: frameHeight, x: -1.37, y: 2.35),
      (w: frameThickness, h: frameHeight, x: 3.37, y: 2.35),
    ]) {
      final framePart = _box(
        width: bar.w,
        height: bar.h,
        depth: 0.1,
        color: _windowFrameColor,
        // Thin trim magnifies shadow-map texels at the desk viewpoint.
        // Keep its lighting and cast shadows without receiving that map.
        receiveShadow: false,
      )..position.setValues(bar.x, bar.y, frameZ);
      scene.add(framePart);
      _registerRoomTapSurface(framePart, _RoomTapTarget.window);
    }

    final rearWindowGlass = three.Mesh(
      three.BoxGeometry(4.45, 2.25, 0.04),
      three.MeshPhongMaterial.fromMap({
        'color': _hex(const Color(0xFFBFD8E8)),
        'transparent': true,
        'opacity': 0.12, // faint pane so the sky beyond shows through
        'depthWrite': false,
      }),
    )..position.setValues(1.0, 2.28, -roomDepth / 2 + 0.22);
    scene.add(rearWindowGlass);
    _addRoomTapTarget(
      scene,
      target: _RoomTapTarget.window,
      width: frameWidth,
      height: frameHeight,
      depth: 0.08,
      x: 1.0,
      y: 2.35,
      z: -roomDepth / 2 + 0.28,
    );

    final mullion = _box(
      width: 0.12,
      // Share the outer uprights' span and plane so both ends join the rails,
      // including when the camera looks up from close to the window.
      height: frameHeight,
      depth: 0.1,
      color: const Color(0xFF5B463B),
      receiveShadow: false,
    )..position.setValues(1.0, 2.35, frameZ);
    scene.add(mullion);
    _registerRoomTapSurface(mullion, _RoomTapTarget.window);

    _addRadiator(scene, roomDepth);
    _addDeskProps(scene, roomDepth);

    final pendantStem = _box(
      width: 0.05,
      height: 0.82,
      depth: 0.05,
      color: const Color(0xFF1D1715),
      castShadow: false,
    )..position.setValues(pendantX, 4.15, pendantZ);
    scene.add(pendantStem);

    final pendant =
        three.Mesh(
            three.SphereGeometry(0.3, 32, 24),
            three.MeshPhongMaterial.fromMap({
              'color': _hex(const Color(0xFFE0BDAD)),
              'emissive': 0xf0b89e,
              'emissiveIntensity': 0.7,
            }),
          )
          ..position.setValues(pendantX, pendantY, pendantZ)
          // The luminous globe must not silhouette itself in the room light.
          ..castShadow = false;
    final pendantHit =
        three.Mesh(
            three.BoxGeometry(.9, .9, .9),
            three.MeshBasicMaterial.fromMap({
              'transparent': true,
              'opacity': 0.0,
              'depthWrite': false,
            }),
          )
          ..position.setValues(pendantX, pendantY, pendantZ)
          ..userData['lightId'] = 'ceiling';
    scene.add(pendantHit);
    _registerRoomTapSurface(pendantHit, _RoomTapTarget.lightSwitch);
    _ceilingBulb = pendant;
    pendant.userData['lightId'] = 'ceiling';
    _registerRoomTapSurface(pendant, _RoomTapTarget.lightSwitch);
    scene.add(pendant);
    final pendantSwitch = _buildLightSwitch('ceiling')
      ..position.setValues(pendantX + .42, pendantY - .45, pendantZ);
    scene.add(pendantSwitch);
    final pullCord = _box(
      width: .015,
      height: .45,
      depth: .015,
      color: const Color(0xFF473B32),
    )..position.setValues(pendantX + .42, pendantY - .18, pendantZ);
    scene.add(pullCord);

    _addDecorDoor(scene, roomWidth, roomDepth);
    scene.add(
      _buildLightSwitch('all')
        ..position.setValues(roomWidth / 2 - .32, 1.25, 1.55)
        ..rotation.y = -math.pi / 2,
    );
    widget.controller.setFixedFurnitureColliders('roomFixtures', [
      for (final object in scene.children.skip(fixedFurnitureStart))
        if (object != rearWindowGlass) ...roomPlacementBoxesForObject(object),
    ]);
    _rebuildSky();
    _syncSkyClock();

    // Drop the imported Mallory sectional into the room as a test. The model
    // loads asynchronously, so we let it stream in without blocking the rest of
    // the scene from appearing. Every knob for it lives in the method below.
    unawaited(_addMallorySectionalTest(scene));
  }

  // ===========================================================================
  // Mallory Tufted Upholstered Sectional — imported glTF/GLB test placement.
  //
  // >>> THIS IS THE PLACE TO TWEAK THE SECTIONAL BY HAND <<<
  // Change a constant below and hot-restart (not just hot-reload) to see it:
  //
  //   _malloryAsset        Which file gets loaded. Export the model to a .glb
  //                        (Blender: File → Export → glTF Binary) so its textures
  //                        are embedded, drop it in assets/, and point this at it.
  //                        The `assets/` line in pubspec.yaml already bundles it.
  //   _malloryAutoFit      When true, the model is auto-scaled to
  //                        _malloryFitCells cells wide so it shows up at a sane
  //                        size whatever units it was authored in. Set it to false
  //                        to scale by hand with _malloryRawScale instead.
  //   _malloryFitCells     Target width in grid cells, used when _malloryAutoFit
  //                        is true.
  //   _malloryRawScale     Manual uniform scale, used when _malloryAutoFit is
  //                        false.
  //   _malloryX/_malloryZ  Where it sits on the floor, in world units. The floor
  //                        spans roughly -5..5 in X and -4..4 in Z; (0, 0) is the
  //                        centre. Larger Z is toward the camera.
  //   _malloryLift         World Y the model's base rests at. The visible plank
  //                        surface is ~0.04, so that is the default; raise (+) to
  //                        float it, lower toward 0 to sink it into the floor.
  //   _malloryQuarterTurns Spin around the vertical axis in 90° steps (0-3),
  //                        same convention as the rest of the room furniture.
  // ===========================================================================
  static const String _malloryAsset = 'assets/upholstered_sectional.glb';
  static const bool _malloryAutoFit = true;
  static const double _malloryFitCells = 3.0;
  static const double _malloryRawScale = 0.01;
  static const double _malloryX = -1.6;
  static const double _malloryZ = 1.6;
  static const double _malloryLift = 0.04;
  static const int _malloryQuarterTurns = 0;

  Future<void> _addMallorySectionalTest(three.Scene scene) async {
    three.Object3D? model;
    try {
      // glTF/GLB is self-contained: textures are embedded, so there is nothing
      // external to resolve. GLTFLoader returns the parsed scene graph.
      final gltf = await three.GLTFLoader().fromAsset(_malloryAsset);
      model = gltf?.scene;
    } catch (error, stackTrace) {
      debugPrint('Mallory sectional failed to load: $error\n$stackTrace');
      return;
    }

    if (model == null || !mounted || _threeJs == null) {
      return;
    }
    final sectional = model;

    // Scale first, measuring the model in its unrotated frame so auto-fit always
    // matches its true width; then apply the rotation. By default we fit the
    // model to a target width so it is visible whatever units it was authored in,
    // otherwise we fall back to the manual scale.
    var scale = _malloryRawScale;
    if (_malloryAutoFit) {
      final nativeSize = three.BoundingBox()
          .setFromObject(sectional)
          .getSize(three.Vector3.zero());
      if (nativeSize.x > 0) {
        scale = _malloryFitCells * RoomEditorController.cellSize / nativeSize.x;
      }
    }
    sectional.scale.setValues(scale, scale, scale);
    sectional.rotation.y = _malloryQuarterTurns * math.pi / 2;

    // Re-measure after scaling/rotating, then rest it on the floor at the target
    // spot. Import pivots are unpredictable, so we recentre from the bounding box
    // rather than trusting the model's own origin. If it parsed but carried no
    // geometry the bounds come back empty (min.y == +infinity); fall back to a
    // plain placement so the model stays in view instead of flying to infinity.
    final bounds = three.BoundingBox().setFromObject(sectional);
    if (bounds.isEmpty()) {
      debugPrint('Mallory sectional loaded but has no geometry to place.');
      sectional.position.setValues(_malloryX, _malloryLift, _malloryZ);
    } else {
      final center = bounds.getCenter(three.Vector3.zero());
      sectional.position.setValues(
        _malloryX - center.x,
        _malloryLift - bounds.min.y,
        _malloryZ - center.z,
      );
      _buildSofaMeshColliders(sectional, scene);
    }

    sectional.traverse((object) {
      object.castShadow = true;
      object.receiveShadow = true;
    });

    if (!mounted || _threeJs == null) {
      return;
    }
    scene.add(sectional);
    _threeJs?.renderer?.shadowMap.needsUpdate = true;
  }

  void _buildSofaMeshColliders(three.Object3D sectional, three.Scene scene) {
    widget.controller.setFixedFurnitureColliders(
      'sectional',
      roomPlacementBoxesForObject(sectional),
    );
    _sofaColliders.clear();
    for (final mesh in _sofaColliderMeshes) {
      scene.remove(mesh);
    }
    _sofaColliderMeshes.clear();

    sectional.updateMatrixWorld(true);
    sectional.traverse((object) {
      if (object is! three.Mesh) {
        return;
      }
      final bounds = three.BoundingBox().setFromObject(object);
      if (bounds.isEmpty()) {
        return;
      }
      final size = bounds.getSize(three.Vector3.zero());
      if (size.x < 0.02 || size.y < 0.02 || size.z < 0.02) {
        return;
      }

      final minY = math.max(0.0, bounds.min.y);
      final maxY = math.min(_sofaColliderHeightLimit, bounds.max.y);
      if (maxY <= minY) {
        return;
      }
      final centerX = (bounds.min.x + bounds.max.x) / 2;
      final centerZ = (bounds.min.z + bounds.max.z) / 2;
      final halfWidth = size.x / 2;
      final halfDepth = size.z / 2;
      _sofaColliders.add((
        centerX: centerX,
        centerZ: centerZ,
        halfWidth: halfWidth,
        halfDepth: halfDepth,
        minY: minY,
        maxY: maxY,
      ));

      final colliderMesh = _createColliderMesh(opacity: 0.12)
        ..position.setValues(centerX, (minY + maxY) / 2, centerZ)
        ..scale.setValues(size.x, maxY - minY, size.z)
        ..visible = widget.showFurnitureColliders;
      _sofaColliderMeshes.add(colliderMesh);
      scene.add(colliderMesh);
    });
  }

  void _addSlopedCeilingDetails(three.Scene scene, double roomDepth) {
    final rearZ = -roomDepth / 2 + 0.24;

    final topRail = _box(
      width: 4.6,
      height: 0.08,
      depth: 0.08,
      color: const Color(0xFF2C2927),
    )..position.setValues(1.65, 4.36, rearZ + 0.06);
    scene.add(topRail);
  }

  void _addRadiator(three.Scene scene, double roomDepth) {
    final rearZ = -roomDepth / 2 + 0.78;
    final body = _box(
      width: 4.7,
      height: 0.46,
      depth: 0.12,
      color: const Color(0xFFC8C0B6),
      y: 0.28,
      z: rearZ,
      receiveShadow: true,
    )..position.x = 0.92;
    scene.add(body);

    for (var index = 0; index < 13; index += 1) {
      final x = -1.26 + index * 0.18;
      final fin = _box(
        width: 0.035,
        height: 0.4,
        depth: 0.04,
        color: const Color(0xFFABA39B),
      )..position.setValues(x + 1.0, 0.29, rearZ + 0.08);
      scene.add(fin);
    }
  }

  // Decorative (non-functional) door on the right wall, in the near half.
  void _addDecorDoor(three.Scene scene, double roomWidth, double roomDepth) {
    final innerX = roomWidth / 2 - 0.21; // inner face of the right wall
    const doorZ = 2.6;
    const doorH = 2.1;
    final doorY = doorH / 2 - 0.05; // bottom resting just above the floor

    // Recessed casing.
    scene.add(
      _box(
        width: 0.06,
        height: doorH + 0.22,
        depth: 1.16,
        color: const Color(0xFF4A3326),
        receiveShadow: true,
      )..position.setValues(innerX - 0.02, doorY + 0.02, doorZ),
    );
    // Door slab.
    scene.add(
      _box(
        width: 0.09,
        height: doorH,
        depth: 0.96,
        color: const Color(0xFF6B4A38),
        receiveShadow: true,
      )..position.setValues(innerX - 0.08, doorY, doorZ),
    );
    // Two inset panels.
    for (final py in [doorY + 0.5, doorY - 0.5]) {
      scene.add(
        _box(
          width: 0.04,
          height: 0.66,
          depth: 0.62,
          color: const Color(0xFF583C2D),
        )..position.setValues(innerX - 0.13, py, doorZ),
      );
    }
    // Brass knob.
    scene.add(
      _box(width: 0.08, height: 0.1, depth: 0.1, color: const Color(0xFFC9A86B))
        ..position.setValues(innerX - 0.16, doorY, doorZ - 0.34),
    );
  }

  void _addWallCornerSeals(
    three.Scene scene,
    double roomWidth,
    double roomDepth,
  ) {
    final x = roomWidth / 2 - _wallCornerSealInset;
    final z = roomDepth / 2 - _wallCornerSealInset;
    for (final corner in [
      (x: -x, z: -z),
      (x: x, z: -z),
      (x: -x, z: z),
      (x: x, z: z),
    ]) {
      scene.add(
        _box(
          width: _wallCornerSealSize,
          height: 5.0,
          depth: _wallCornerSealSize,
          color: const Color(0xFF958B82),
          castShadow: false,
          receiveShadow: true,
        )..position.setValues(corner.x, 2.4, corner.z),
      );
    }
  }

  // === Landscape beyond the window ==========================================
  // The outdoor view is deliberately layered over a long stretch of Z depth:
  // sky and celestial bodies, distant clouds, hills, trees, then nearby rain.
  // This keeps the window from reading like a painted panel on the back wall.

  double _resolveTimeOfDay() {
    final t = widget.skyTimeOfDay;
    if (t != null) {
      return (t % 1.0 + 1.0) % 1.0;
    }
    return skyTimeOfDayForDateTime(DateTime.now());
  }

  void _rebuildSky() {
    final threeJs = _threeJs;
    if (threeJs == null) {
      return;
    }
    final previousCloudXs = [
      for (final cloud in _skyCloudGroups) cloud.position.x,
    ];
    final previousRainPositions = [
      for (final drop in _skyRainDrops)
        (x: drop.position.x, y: drop.position.y),
    ];
    final previous = _skyGroup;
    if (previous != null) {
      threeJs.scene.remove(previous);
      previous.dispose(); // free the old group's geometries/materials
    }
    _skySun = null;
    _skyStars = null;
    _skyMoon = null;
    _activeSkyLook = null;
    _skyCloudGroups.clear();
    _skyRainDrops.clear();
    // The scenery comes first: clouds are placed clear of its terrain.
    var landscape = _landscape;
    if (landscape != null &&
        _landscapeEnvironment != widget.outdoorEnvironment) {
      threeJs.scene.remove(landscape.group);
      landscape.dispose();
      landscape = null;
    }
    landscape ??= OutdoorScene.build(
      widget.outdoorEnvironment,
      wallZ:
          -RoomEditorController.roomDepth * RoomEditorController.cellSize / 2,
    );
    _landscape = landscape;
    _landscapeEnvironment = widget.outdoorEnvironment;
    final time = _resolveTimeOfDay();
    final group = _buildSky(time, widget.skyWeather);
    final reusableClouds = math.min(
      previousCloudXs.length,
      _skyCloudGroups.length,
    );
    for (var index = 0; index < reusableClouds; index += 1) {
      _skyCloudGroups[index].position.x = previousCloudXs[index];
    }
    final reusableRain = math.min(
      previousRainPositions.length,
      _skyRainDrops.length,
    );
    for (var index = 0; index < reusableRain; index += 1) {
      _skyRainDrops[index].position
        ..x = previousRainPositions[index].x
        ..y = previousRainPositions[index].y;
    }
    _skyGroup = group;
    threeJs.scene.add(group);

    if (landscape.group.parent == null) {
      threeJs.scene.add(landscape.group);
    }
    landscape.relight(_outdoorLight(time, _activeSkyLook!, widget.skyWeather));
    _syncRoomLighting();
  }

  // Auto mode rebuilds atmospheric colours periodically while the animation
  // callback moves the sun and moon smoothly from the live device clock.
  void _syncSkyClock() {
    final live = widget.skyTimeOfDay == null;
    if (live && _renderActive && _threeConfigured) {
      _skyClockTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted && _threeJs != null && widget.skyTimeOfDay == null) {
          _rebuildSky();
        }
      });
    } else {
      _skyClockTimer?.cancel();
      _skyClockTimer = null;
    }
  }

  void _animateSky(double dt) {
    if (_skyGroup == null || !widget.isActive) {
      return;
    }
    _skyStars?.advance(dt);

    for (var index = 0; index < _skyCloudGroups.length; index += 1) {
      final cloud = _skyCloudGroups[index];
      // Slow enough to stay calm, quick enough to see the sky moving.
      cloud.position.x += dt * (0.16 + (index % 3) * 0.07);
      if (cloud.position.x > 78) {
        cloud.position.x = -68;
      }
    }

    _landscape?.animate(dt);

    for (var index = 0; index < _skyRainDrops.length; index += 1) {
      final drop = _skyRainDrops[index];
      final speed = 2.8 + (index % 5) * 0.32;
      drop.position.y -= dt * speed;
      drop.position.x -= dt * speed * 0.08;
      if (drop.position.y < -1.2) {
        drop.position.y += 9.2;
        drop.position.x += 0.72;
      }
    }

    if (widget.skyTimeOfDay != null) {
      return;
    }
    _liveSkyUpdateElapsed += dt;
    if (_liveSkyUpdateElapsed < 0.2) {
      return;
    }
    _liveSkyUpdateElapsed = 0;
    _positionCelestialBodies(_resolveTimeOfDay());
  }

  three.Group _buildSky(double time, SkyWeather weather) {
    final group = three.Group();
    final roomDepth =
        RoomEditorController.roomDepth * RoomEditorController.cellSize;
    final wallZ = -roomDepth / 2;
    final skyScale = _skyDepthScale;
    final backdropZ = wallZ - 45 * skyScale;
    final celestialZ = wallZ - 44.5 * skyScale;
    final look = _skyLook(time, weather);
    _activeSkyLook = look;

    final backdropCenterX = _windowProjectionCenterX(backdropZ, wallZ);
    group.add(
      buildRoomSkyDome(
        horizon: look.horizon,
        zenith: look.zenith,
        center: three.Vector3(1.0, 2.32, wallZ - 1.35),
        // A broad low-altitude glow makes dawn and dusk legible even when
        // the actual disc is partially hidden by the hills.
        glow: look.horizonGlow,
        glowStrength: math.max(
          look.twilightStrength * 0.55,
          widget.outdoorEnvironment == OutdoorEnvironment.city
              ? (1 - look.daylight / 0.35).clamp(0.0, 1.0) * 0.8
              : 0.0,
        ),
      ),
    );

    if (look.isNight && look.celestialOpacity > .01) {
      // Few stars survive the glow of a city; elsewhere a faint band of many
      // small ones crosses the sky as well.
      final city = widget.outdoorEnvironment == OutdoorEnvironment.city;
      final stars = <({double x, double y, double size, double brightness})>[];
      for (final star in seededSkyStars(city ? 26 : 340)) {
        // Spread from the horizon well up overhead, thinning as they climb.
        final y = 2.1 + math.pow(star.y, 1.25) * 44 * skyScale;
        // Thicker air near the horizon dims them.
        final clear = ((star.y - 0.02) / 0.25).clamp(0.25, 1.0);
        stars.add((
          x: backdropCenterX + (star.x - 0.5) * 190 * skyScale,
          y: y,
          size: star.radius * 3.4 * skyScale,
          brightness: star.opacity * clear * (city ? 0.7 : 1.0),
        ));
      }
      if (!city) {
        final band = math.Random(0x3117);
        for (var i = 0; i < 520; i += 1) {
          final along = band.nextDouble();
          final spread = (band.nextDouble() + band.nextDouble() - 1) * 0.09;
          final bx = along;
          final by = 0.05 + along * 0.9 + spread;
          if (by < 0 || by > 1) {
            continue;
          }
          stars.add((
            x: backdropCenterX + (bx - 0.5) * 190 * skyScale,
            y: 2.1 + by * 44 * skyScale,
            size: (0.12 + band.nextDouble() * 0.1) * skyScale,
            brightness: 0.3 + band.nextDouble() * 0.4,
          ));
        }
      }
      _skyStars = SkyStars(stars: stars, opacity: look.celestialOpacity)
        ..position.z = backdropZ + 0.45;
      group.add(_skyStars!);
    }

    _skySun = SkySun(
      radius: 1.0 * skyScale,
      color: look.sun,
      opacity: look.celestialOpacity,
    )..position.z = celestialZ;
    _skyMoon = SkyMoon(radius: 0.95 * skyScale, opacity: look.celestialOpacity)
      ..position.z = celestialZ + 0.1;
    group
      ..add(_skySun!)
      ..add(_skyMoon!);
    _positionCelestialBodies(time);

    final cloudBanks =
        weather == SkyWeather.overcast || weather == SkyWeather.rain;
    final cloudDusk = (1 - look.daylight / 0.4).clamp(0.0, 1.0) * 0.92;
    for (var cloudIndex = 0; cloudIndex < look.clouds; cloudIndex += 1) {
      final farLayer = cloudIndex.isEven;
      // Over the city, clouds pass behind the skyline rather than across it.
      final cloudZ = skyScale > 1
          ? wallZ - (farLayer ? 68.0 : 62.0)
          : wallZ - (farLayer ? 33.0 : 28.0);
      final cloudCenterX = _windowProjectionCenterX(cloudZ, wallZ);
      final spread = farLayer ? 112.0 : 92.0;
      final cloudScale =
          ((farLayer ? 2.1 : 1.7) + (cloudIndex % 3) * 0.2) * skyScale;
      // Keep the flat cloud base above any cliff, ridge or tower it drifts
      // past at this depth.
      final cloudFloor =
          (_landscape?.cloudFloor(wallZ - cloudZ) ?? -10) +
          0.35 * cloudScale +
          1.0;
      final cloud =
          _buildCloud(
              variant: cloudIndex,
              scale: cloudScale,
              // Clouds lose their daylight after dark instead of glowing white.
              color: _lerpColor(look.cloudColor, 0x232A38, cloudDusk),
              shadowColor: _lerpColor(look.cloudShadow, 0x10141C, cloudDusk),
              opacity: look.cloudOpacity,
            )
            ..scale.setValues(cloudBanks ? 1.65 : 1, cloudBanks ? .55 : 1, 1)
            ..position.setValues(
              cloudCenterX +
                  (((cloudIndex * 37 + 47) % 101) / 101.0 - 0.5) * spread,
              math.max(5.5, cloudFloor) +
                  (((cloudIndex * 61) % 97) / 97.0) * 8.5,
              cloudZ,
            );
      group.add(cloud);
      _skyCloudGroups.add(cloud);
    }

    if (look.rain) {
      final rainZ = wallZ - 2.2;
      final rainCenterX = _windowProjectionCenterX(rainZ, wallZ);
      for (var rainIndex = 0; rainIndex < 58; rainIndex += 1) {
        final drop = _skyPanel(
          width: 0.035,
          height: 0.55 + (rainIndex % 4) * 0.12,
          depth: 0.025,
          color: 0xC5D1DD,
          x: rainCenterX + (((rainIndex * 29) % 103) / 103.0 - 0.5) * 9.5,
          y: -0.8 + (((rainIndex * 71) % 107) / 107.0) * 8.8,
          z: rainZ - (rainIndex % 4) * 0.35,
          opacity: 0.35 + (rainIndex % 3) * 0.1,
        )..rotation.z = -0.14;
        group.add(drop);
        _skyRainDrops.add(drop);
      }
    }

    return group;
  }

  double _windowProjectionCenterX(double z, double wallZ) {
    const windowCenterX = 1.0;
    return windowCenterX * (z / wallZ);
  }

  void _positionCelestialBodies(double time) {
    final look = _activeSkyLook;
    final sun = _skySun;
    final moon = _skyMoon;
    if (look == null || sun == null || moon == null) {
      return;
    }

    final roomDepth =
        RoomEditorController.roomDepth * RoomEditorController.cellSize;
    final wallZ = -roomDepth / 2;
    final skyScale = _skyDepthScale;
    final celestialZ = wallZ - 44.5 * skyScale;
    final centerX = _windowProjectionCenterX(celestialZ, wallZ);
    const horizonY = _eyeHeight;
    final horizontalRadius = 15.0 * skyScale;
    final verticalRadius = 11.5 * skyScale;

    final sunArc = skyCelestialArc(time);
    sun
      ..visible = look.celestialOpacity > 0.01 && sunArc.altitude > -0.055
      ..position.x = centerX + sunArc.horizontal * horizontalRadius
      ..position.y = horizonY + sunArc.altitude * verticalRadius
      ..setAltitude(sunArc.altitude)
      ..lookAt(_moonFacing.setValues(1, _eyeHeight, wallZ + 0.6));

    final moonArc = skyCelestialArc(time, moon: true);
    moon
      ..visible = look.celestialOpacity > 0.01 && moonArc.altitude > -0.055
      ..position.x = centerX + moonArc.horizontal * horizontalRadius
      ..position.y = horizonY + moonArc.altitude * verticalRadius;
    moon
      ..setAltitude(moonArc.altitude)
      // Always face-on, or it would flatten to an oval off to the side.
      ..lookAt(_moonFacing.setValues(1, _eyeHeight, wallZ + 0.6));

    // Water highlights aim at whichever of the two is up.
    final key = look.isNight ? moon : sun;
    _landscape?.setKeyLightPosition(
      key.position.x,
      key.position.y,
      key.position.z,
    );
  }

  three.Group _buildCloud({
    required int variant,
    required double scale,
    required int color,
    required int shadowColor,
    required double opacity,
  }) {
    return three.Group()..add(
      buildOutdoorCloud(
        variant: variant,
        scale: scale,
        color: color,
        shadowColor: shadowColor,
        opacity: opacity,
      ),
    );
  }

  _SkyLook _skyLook(double time, SkyWeather weather) {
    // Anchor palettes (RGB) around the day; interpolate between the two nearest.
    const anchors = [
      (t: 0.0, zenith: 0x070B18, horizon: 0x141D33, sun: 0xE6EBF5),
      (t: 0.20, zenith: 0x17213C, horizon: 0x463B5B, sun: 0xFFB58A),
      (t: 0.245, zenith: 0x3D4A78, horizon: 0xC56C62, sun: 0xFFB36B),
      (t: 0.285, zenith: 0x6682B5, horizon: 0xF5B276, sun: 0xFFD49C),
      (t: 0.50, zenith: 0x3F86CF, horizon: 0xA7D2EF, sun: 0xFFF3D4),
      (t: 0.68, zenith: 0x5881AE, horizon: 0xF2B16E, sun: 0xFFD28A),
      (t: 0.735, zenith: 0x51456F, horizon: 0xE06F4E, sun: 0xFF9954),
      (t: 0.79, zenith: 0x202743, horizon: 0x59405D, sun: 0xFF8A5C),
      (t: 1.0, zenith: 0x070B18, horizon: 0x141D33, sun: 0xE6EBF5),
    ];
    var lo = anchors.first;
    var hi = anchors.last;
    for (var i = 0; i < anchors.length - 1; i += 1) {
      if (time >= anchors[i].t && time <= anchors[i + 1].t) {
        lo = anchors[i];
        hi = anchors[i + 1];
        break;
      }
    }
    final span = hi.t - lo.t;
    final f = span <= 0 ? 0.0 : (time - lo.t) / span;
    var zenith = _lerpColor(lo.zenith, hi.zenith, f);
    var horizon = _lerpColor(lo.horizon, hi.horizon, f);
    final sun = _lerpColor(lo.sun, hi.sun, f);
    final sunArc = skyCelestialArc(time);
    final isNight = sunArc.altitude <= -0.05;
    final daylight = ((sunArc.altitude + 0.12) / 1.12)
        .clamp(0.0, 1.0)
        .toDouble();
    double cyclicDistance(double a, double b) {
      final direct = (a - b).abs();
      return math.min(direct, 1 - direct);
    }

    final twilightStrength = math.max(
      (1 - cyclicDistance(time, 0.25) / 0.085).clamp(0.0, 1.0),
      (1 - cyclicDistance(time, 0.75) / 0.085).clamp(0.0, 1.0),
    );
    var horizonGlow = _lerpColor(0x718DAD, sun, twilightStrength);

    final clouds = skyCloudCount(weather, cloudCover: widget.skyCloudCover);
    var rain = false;
    var cloudColor = 0xF4F1EC;
    var cloudShadow = 0xC5CBD2;
    var cloudOpacity = 0.72;
    final celestialOpacity = skyCelestialOpacity(
      weather,
      cloudCover: widget.skyCloudCover,
    );
    switch (weather) {
      case SkyWeather.clear:
        cloudOpacity = 0.84;
      case SkyWeather.cloudy:
        cloudColor = 0xF0ECE6;
        cloudShadow = 0xB0B6BD;
        cloudOpacity = 0.94;
        zenith = _lerpColor(
          zenith,
          _lerpColor(0x1C2435, 0x9AA3AD, daylight),
          0.25,
        );
        horizon = _lerpColor(
          horizon,
          _lerpColor(0x2B3546, 0xB8BEC6, daylight),
          0.25,
        );
      case SkyWeather.overcast:
        cloudColor = 0xAFB4BB;
        cloudShadow = 0x858B92;
        cloudOpacity = 1;
        zenith = _lerpColor(
          zenith,
          _lerpColor(0x141A24, 0x8C9298, daylight),
          0.6,
        );
        horizon = _lerpColor(
          horizon,
          _lerpColor(0x26303B, 0xA2A7AD, daylight),
          0.6,
        );
        horizonGlow = _lerpColor(
          horizonGlow,
          _lerpColor(0x26303B, 0xA7ACB2, daylight),
          0.72,
        );
      case SkyWeather.rain:
        rain = true;
        cloudColor = 0x7E848C;
        cloudShadow = 0x555B63;
        cloudOpacity = 1;
        zenith = _lerpColor(
          zenith,
          _lerpColor(0x101620, 0x5C6066, daylight),
          0.65,
        );
        horizon = _lerpColor(
          horizon,
          _lerpColor(0x1C2530, 0x6E7378, daylight),
          0.65,
        );
        horizonGlow = _lerpColor(
          horizonGlow,
          _lerpColor(0x1C2530, 0x737A82, daylight),
          0.8,
        );
    }

    // City nights are near-black overhead with a band of light-polluted haze
    // low on the horizon. Fog follows the horizon, so towers stay dark too.
    if (widget.outdoorEnvironment == OutdoorEnvironment.city) {
      final night = 1 - (daylight / 0.35).clamp(0.0, 1.0);
      zenith = _lerpColor(zenith, 0x050A13, night * 0.92);
      horizon = _lerpColor(horizon, 0x0D1722, night * 0.92);
      horizonGlow = _lerpColor(horizonGlow, 0x2B3744, night);
    }

    return _SkyLook(
      zenith: zenith,
      horizon: horizon,
      horizonGlow: horizonGlow,
      sun: sun,
      moon: 0xFFFFFF,
      isNight: isNight,
      twilightStrength: twilightStrength,
      celestialOpacity: celestialOpacity,
      clouds: clouds,
      cloudColor: cloudColor,
      cloudShadow: cloudShadow,
      cloudOpacity: cloudOpacity,
      rain: rain,
      daylight: daylight,
    );
  }

  /// Maps the sky palette onto the baked landscape lighting. The key light is
  /// biased toward the house so the sunlit sides of trees face the window,
  /// rather than the backlit silhouettes a sun in the view would give.
  OutdoorLight _outdoorLight(double time, _SkyLook look, SkyWeather weather) {
    final day = look.daylight;
    final arc = skyCelestialArc(time, moon: look.isNight);
    var kx = arc.horizontal * 0.8;
    var ky = math.max(arc.altitude, 0.16);
    var kz = 0.62;
    final length = math.sqrt(kx * kx + ky * ky + kz * kz);
    kx /= length;
    ky /= length;
    kz /= length;
    final (sunWeather, ambientBoost, fogAmount, saturation) = switch (weather) {
      SkyWeather.clear => (1.0, 0.0, 0.72, 1.0),
      SkyWeather.cloudy => (0.72, 0.06, 0.8, 0.92),
      SkyWeather.overcast => (0.28, 0.16, 0.92, 0.68),
      SkyWeather.rain => (0.14, 0.14, 1.0, 0.52),
    };
    final night = 1 - day;
    return OutdoorLight(
      sunX: kx,
      sunY: ky,
      sunZ: kz,
      sun: look.isNight ? 0x9FB4E2 : look.sun,
      sunStrength:
          (0.3 + 0.48 * day + look.twilightStrength * 0.3) * sunWeather,
      sky: _lerpColor(
        _lerpColor(0x34467A, 0xC4DCF4, day),
        look.horizonGlow,
        look.twilightStrength * 0.45,
      ),
      ground: _lerpColor(0x202232, 0xC79C5A, day),
      ambientStrength: 0.28 + 0.26 * day + ambientBoost,
      fog: look.horizon,
      fogAmount: fogAmount,
      shadowStrength: (0.2 + 0.5 * day) * sunWeather,
      saturation: saturation * (1 - night * 0.3),
      windowGlow: ((0.5 - day) / 0.35).clamp(0.0, 1.0) * 0.9,
      daylight: day,
      twilight: look.twilightStrength,
      clearness: sunWeather,
      zenith: look.zenith,
    );
  }

  int _lerpColor(int a, int b, double t) {
    final tt = t.clamp(0.0, 1.0);
    int channel(int shift) {
      final ca = (a >> shift) & 0xff;
      final cb = (b >> shift) & 0xff;
      return (ca + (cb - ca) * tt).round().clamp(0, 255);
    }

    return (channel(16) << 16) | (channel(8) << 8) | channel(0);
  }

  three.Mesh _skyPanel({
    required double width,
    required double height,
    required int color,
    double depth = 0.05,
    double x = 0,
    double y = 0,
    double z = 0,
    double opacity = 1.0,
  }) {
    return three.Mesh(
      three.BoxGeometry(width, height, depth),
      three.MeshBasicMaterial.fromMap({
        'color': color & 0x00ffffff,
        if (opacity < 1.0) 'transparent': true,
        if (opacity < 1.0) 'opacity': opacity,
      }),
    )..position.setValues(x, y, z);
  }

  String? _lightIdForObject(three.Object3D? object) {
    while (object != null) {
      final id = object.userData['lightId'];
      if (id is String) return id;
      object = object.parent;
    }
    return null;
  }

  three.Group _buildLightSwitch(String id) {
    final group = three.Group()..userData['lightId'] = id;
    group.add(
      _box(
        width: .18,
        height: .24,
        depth: .035,
        color: const Color(0xFFEDE7DD),
      ),
    );
    final rocker = _box(
      width: .105,
      height: .15,
      depth: .035,
      color: const Color(0xFFB7CBB0),
      z: .025,
    );
    group.add(rocker);
    _lightRockers[id] = rocker;
    _registerRoomTapSurface(group, _RoomTapTarget.lightSwitch);
    return group;
  }

  void _dismissLightControl() {
    _lightControlEntry?.remove();
    _lightControlEntry?.dispose();
    _lightControlEntry = null;
  }

  Future<void> _requestLightToggle(String id, three.Vector3? anchor) async {
    if (!mounted) return;
    _dismissLightControl();
    final on = id == 'all'
        ? widget.controller.anyElectricLightOn
        : widget.controller.isLightOn(id);
    final action = id == 'candle'
        ? (on ? 'Extinguish' : 'Light')
        : (on ? 'Turn off' : 'Turn on');
    final name = id == 'all'
        ? 'all electric lights'
        : id == 'candle'
        ? 'the candle'
        : id == 'ceiling'
        ? 'the ceiling light'
        : 'this lamp';
    final view = context.findRenderObject() as RenderBox?;
    final overlayState = Overlay.of(context);
    final overlay = overlayState.context.findRenderObject() as RenderBox?;
    if (view == null || overlay == null) return;
    final object = id == 'ceiling'
        ? _ceilingBulb
        : id == 'candle'
        ? _candleFlame?.parent
        : _sceneFurniture[id]?.visualRoot;
    object?.updateWorldMatrix(true, true);
    final bounds = object == null
        ? null
        : three.BoundingBox().setFromObject(object);
    final worldPoints = bounds == null || bounds.isEmpty()
        ? [anchor?.clone() ?? _camera.position.clone()]
        : [
            for (final x in [bounds.min.x, bounds.max.x])
              for (final y in [bounds.min.y, bounds.max.y])
                for (final z in [bounds.min.z, bounds.max.z])
                  three.Vector3(x, y, z),
          ];
    _lightControlEntry = OverlayEntry(
      builder: (context) {
        final points = [
          for (final world in worldPoints) world.clone()..project(_camera),
        ];
        if (points.every((p) => p.z < -1 || p.z > 1)) {
          return const SizedBox.shrink();
        }
        final screen = points
            .map(
              (p) => overlay.globalToLocal(
                view.localToGlobal(
                  Offset(
                    (p.x + 1) * view.size.width / 2,
                    (1 - p.y) * view.size.height / 2,
                  ),
                ),
              ),
            )
            .toList();
        final rect = Rect.fromLTRB(
          screen.map((p) => p.dx).reduce(math.min),
          screen.map((p) => p.dy).reduce(math.min),
          screen.map((p) => p.dx).reduce(math.max),
          screen.map((p) => p.dy).reduce(math.max),
        );
        final position = roomLightControlPosition(
          rect,
          overlay.size,
          MediaQuery.paddingOf(context),
        );
        return Positioned(
          left: position.dx,
          top: position.dy,
          child: RoomLightControl(
            isOn: on,
            action: action,
            semanticLabel: '$action $name',
            onDismiss: _dismissLightControl,
            onPressed: () {
              _dismissLightControl();
              if (id == 'all') {
                widget.controller.toggleAllElectricLights();
              } else {
                widget.controller.toggleLight(id);
              }
            },
          ),
        );
      },
    );
    overlayState.insert(_lightControlEntry!);
  }

  void _syncRoomLighting() {
    final day = _activeSkyLook?.daylight ?? .5;
    _roomAmbient?.intensity = .018 + .2 * day;
    _roomHemisphere?.intensity = .025 + .42 * day;
    _daylight?.intensity = .025 + 1.18 * day;
    for (final entry in _electricLamps.entries) {
      entry.value.intensity = widget.controller.isLightOn(entry.key)
          ? (entry.key == 'ceiling' ? .72 : .35)
          : 0;
    }
    _ceilingBulb?.material?.emissiveIntensity =
        widget.controller.isLightOn('ceiling') ? .7 : 0;
    _candleFlame?.visible = widget.controller.isLightOn('candle');
    _candleLight?.intensity = widget.controller.isLightOn('candle') ? .22 : 0;
    for (final entry in _lightRockers.entries) {
      final on = entry.key == 'all'
          ? widget.controller.anyElectricLightOn
          : widget.controller.isLightOn(entry.key);
      entry.value.rotation.x = on ? -.12 : .12;
      entry.value.material!.color = three.Color.fromHex32(
        on ? 0xB7CBB0 : 0x81796F,
      );
    }
  }

  void _animateCandle(double dt) {
    final flame = _candleFlame;
    if (flame == null || !widget.isActive) return;
    flame.updateWorldMatrix(true, false);
    _flameWorld.setFromMatrixPosition(flame.matrixWorld);
    final lit = widget.controller.isLightOn('candle');
    final extinguish = _candleMotion.advance(
      dt,
      cameraX: _camera.position.x,
      cameraY: _camera.position.y,
      cameraZ: _camera.position.z,
      flameX: _flameWorld.x,
      flameY: _flameWorld.y,
      flameZ: _flameWorld.z,
      lit: lit,
    );
    if (extinguish && lit) {
      widget.controller.setLightOn('candle', false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The draft blew out the candle. Tap it to relight.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
    flame.rotation.set(_candleMotion.leanZ, 0, -_candleMotion.leanX);
    flame.scale.setValues(1, _candleMotion.brightness, 1);
    _candleLight?.intensity = widget.controller.isLightOn('candle')
        ? .22 * _candleMotion.brightness
        : 0;
  }

  void _addDeskProps(three.Scene scene, double roomDepth) {
    final deskZ = -roomDepth / 2 + 0.36;

    // Seat top is y 0.87 (window seat centre 0.7 + half its 0.34 height).
    final props = buildWindowDeskFurniture(roomDepth: roomDepth);
    scene.add(props.root);
    _registerRoomTapSurface(props.root, _RoomTapTarget.desk);
    _registerRoomTapSurface(props.radio, _RoomTapTarget.radio);
    _candleFlame = props.flame;
    props.candle.userData['lightId'] = 'candle';
    _registerRoomTapSurface(props.candle, _RoomTapTarget.lightSwitch);
    _candleLight = three.PointLight(0xffb45a, .22, 4.2, 2)
      ..position.setValues(0, .15, 0);
    props.candle.add(_candleLight!);

    // Invisible hit box around the radio so tapping it opens the music picker.
    // A touch larger than the body; normal depth ordering still applies.
    _addRoomTapTarget(
      scene,
      target: _RoomTapTarget.radio,
      width: 0.92,
      height: 0.6,
      depth: 0.5,
      x: 1.5,
      y: 1.12,
      z: deskZ + 0.05,
    );
  }

  void _registerRoomTapSurface(three.Object3D object, _RoomTapTarget target) {
    object.userData['roomTapTarget'] = target;
    _roomTapTargets.add(object);
  }

  void _addRoomTapTarget(
    three.Scene scene, {
    required _RoomTapTarget target,
    required double width,
    required double height,
    required double depth,
    required double x,
    required double y,
    required double z,
  }) {
    final material = three.MeshBasicMaterial.fromMap({
      'color': 0xffffff,
      'transparent': true,
      'opacity': 0.0,
      'depthWrite': false,
    });
    final mesh = three.Mesh(three.BoxGeometry(width, height, depth), material)
      ..position.setValues(x, y, z)
      ..userData['roomTapTarget'] = target
      ..renderOrder = 20;
    _roomTapTargets.add(mesh);
    scene.add(mesh);
    if (target == _RoomTapTarget.window) {
      mesh.updateMatrixWorld(true);
      _windowBounds = three.BoundingBox().setFromObject(mesh);
    }
  }

  void _attachPointerEvents() {
    if (_pointerEventsAttached) {
      return;
    }

    final threeJs = _threeJs;
    if (threeJs == null) {
      return;
    }

    final dom = threeJs.globalKey.currentState;
    if (dom == null) {
      return;
    }

    dom.addEventListener(three.PeripheralType.pointerdown, _onPointerDown);
    dom.addEventListener(three.PeripheralType.pointermove, _onPointerMove);
    dom.addEventListener(three.PeripheralType.pointerup, _onPointerUp);
    dom.addEventListener(
      three.PeripheralType.pointercancel,
      _cancelPointerSequence,
    );
    dom.addEventListener(
      three.PeripheralType.pointerleave,
      _cancelPointerSequence,
    );
    dom.addEventListener(three.PeripheralType.wheel, _onZoom);
    _pointerEventsAttached = true;
  }

  void _detachPointerEvents() {
    if (!_pointerEventsAttached) {
      return;
    }

    final threeJs = _threeJs;
    if (threeJs == null) {
      _pointerEventsAttached = false;
      return;
    }

    final dom = threeJs.globalKey.currentState;
    if (dom == null) {
      _pointerEventsAttached = false;
      return;
    }

    dom.removeEventListener(three.PeripheralType.pointerdown, _onPointerDown);
    dom.removeEventListener(three.PeripheralType.pointermove, _onPointerMove);
    dom.removeEventListener(three.PeripheralType.pointerup, _onPointerUp);
    dom.removeEventListener(
      three.PeripheralType.pointercancel,
      _cancelPointerSequence,
    );
    dom.removeEventListener(
      three.PeripheralType.pointerleave,
      _cancelPointerSequence,
    );
    dom.removeEventListener(three.PeripheralType.wheel, _onZoom);
    _pointerEventsAttached = false;
  }

  void _cancelPointerSequence([dynamic event]) {
    _cancelPendingRoomTap();
    _activePointers.clear();
    _activePointerPositions.clear();
    _multiTouchSequenceActive = false;
    _cancelInteraction();
  }

  void _onPointerDown(dynamic event) {
    _dismissLightControl();
    if (!widget.gesturesEnabled) return;
    final pointerId = (event.pointerId as num).toInt();
    _activePointers.add(pointerId);
    _activePointerPositions[pointerId] = Offset(
      _eventClientX(event),
      _eventClientY(event),
    );
    if (_isPinching) {
      // More than one finger is a gesture, not a drag/tilt.
      _multiTouchSequenceActive = true;
      _cancelPendingRoomTap();
      _cancelInteraction();
      return;
    }
    _recordPointerPosition(event, isDown: true);
    _pointerDownTime = _pointerClock.elapsed;
    _pendingTapTarget = null;
    _pendingTapAnchor = null;
    _pendingFocusIdentity = null;
    _pendingFurnitureTapItemId = null;
    _cameraTiltCandidate = false;
    _cameraTiltActive = false;
    _updatePointer(event);
    _camera.updateMatrixWorld(true);
    _raycaster.setFromCamera(_pointer, _camera);
    final hit = nearestRoomTapIntersection(
      _raycaster,
      furniture: _sceneFurniture.values.map((item) => item.root).toList(),
      surfaces: _roomTapTargets,
    );
    if (!widget.canMoveFurniture &&
        _resolveRoomTapTarget(hit?.object) == _RoomTapTarget.lightSwitch) {
      _pendingTapTarget = _RoomTapTarget.lightSwitch;
      _pendingTapAnchor = hit?.point?.clone();
      _pendingFocusIdentity = _lightIdForObject(hit?.object);
      _beginCameraTiltCandidate(event);
      return;
    }
    final sceneFurniture = _resolveSceneFurniture(hit?.object);
    if (sceneFurniture == null) {
      _pendingTapTarget = _resolveRoomTapTarget(hit?.object);
      _pendingTapAnchor = hit?.point?.clone();
      _pendingFocusIdentity = _pendingTapTarget?.name;
      if (!widget.canMoveFurniture) widget.controller.selectItem(null);
      _beginCameraTiltCandidate(event);
      return;
    }

    final placed = widget.controller.placedItemById(sceneFurniture.itemId);
    if (!widget.canMoveFurniture) {
      if (placed != null) {
        _pendingTapTarget = _tapTargetForDefinition(
          widget.controller.definitionFor(placed.definitionId),
        );
        _pendingTapAnchor = hit?.point?.clone();
        _pendingFocusIdentity = sceneFurniture.itemId;
      }
      _beginCameraTiltCandidate(event);
      return;
    }

    _pendingFurnitureTapItemId = sceneFurniture.itemId;
    if (placed == null ||
        widget.controller.selectedItemId != sceneFurniture.itemId) {
      _beginCameraTiltCandidate(event);
      return;
    }

    if (widget.rotateSelectedWithDrag) {
      if (widget.controller.definitionFor(placed.definitionId).canRotate) {
        _activeRotationItemId = sceneFurniture.itemId;
        _rotationDragLastX = _eventClientX(event);
      }
      return;
    }

    _dragPlane.setFromNormalAndCoplanarPoint(
      three.Vector3(0, 1, 0),
      three.Vector3(0, placed.elevation, 0),
    );
    if (_raycaster.ray.intersectPlane(_dragPlane, _dragIntersection) == null) {
      return;
    }
    _activeDragItemId = sceneFurniture.itemId;
    _dragPreviewValid = true;
    _dragOffset
      ..setFrom(_dragIntersection)
      ..sub(sceneFurniture.root.position);

    _syncSceneWithController();
  }

  void _onPointerMove(dynamic event) {
    if (!widget.gesturesEnabled ||
        !_activePointers.contains((event.pointerId as num).toInt())) {
      return;
    }
    if (_isPinching) {
      _activePointerPositions[(event.pointerId as num).toInt()] = Offset(
        _eventClientX(event),
        _eventClientY(event),
      );
      if (_isCameraHeightPanning) {
        _updateCameraHeightPan();
      } else if (_isCameraPanning) {
        _updateCameraPan();
      } else {
        _lastPanCentroid = null;
      }
      return;
    }
    _recordPointerPosition(event, isDown: false);
    if (_pointerTravel > 10) {
      _cancelPendingRoomTap();
      _pendingTapTarget = null;
      _pendingFurnitureTapItemId = null;
    }

    if (_activeRotationItemId != null) {
      final x = _eventClientX(event);
      final deltaX = x - _rotationDragLastX;
      _rotationDragLastX = x;
      if (_pointerTravel > 10 && deltaX.abs() > 0.1) {
        widget.onRotateSelectedBy?.call(deltaX * _rotationDragDegreesPerPixel);
      }
      return;
    }

    if (_activeDragItemId == null) {
      _updateCameraTilt(event);
      return;
    }

    _updateDragPreview(event);
  }

  bool _updateDragPreview(dynamic event) {
    final placed = widget.controller.placedItemById(_activeDragItemId!);
    if (placed == null) {
      return false;
    }

    _updatePointer(event);
    _raycaster.setFromCamera(_pointer, _camera);

    if (_raycaster.ray.intersectPlane(_dragPlane, _dragIntersection) == null) {
      return false;
    }

    final draggedWorld = _dragIntersection.clone()..sub(_dragOffset);
    final previewOrigin = _worldToGridOrigin(
      definitionId: placed.definitionId,
      rotationDegrees: placed.rotationDegrees,
      x: draggedWorld.x,
      z: draggedWorld.z,
    );

    _dragPreviewValid = widget.controller.canOccupy(
      definitionId: placed.definitionId,
      origin: previewOrigin,
      rotationQuarterTurns: placed.rotationQuarterTurns,
      rotationDegrees: placed.rotationDegrees,
      elevation: placed.elevation,
      ignoringInstanceId: placed.instanceId,
    );
    if (_dragPreviewValid) _dragPreviewOrigin = previewOrigin;
    _syncSceneWithController();
    return true;
  }

  void _onPointerUp([dynamic event]) {
    if (!widget.gesturesEnabled) return;
    if (event != null) {
      final pointerId = (event.pointerId as num).toInt();
      if (!_activePointers.remove(pointerId)) return;
      _activePointerPositions.remove(pointerId);
      _lastPanCentroid = _isCameraPanning
          ? _pointerCentroid(minPointers: _cameraPanPointerCount)
          : null;
      _recordPointerPosition(event, isDown: false);
    }

    if (_multiTouchSequenceActive) {
      _pendingTapTarget = null;
      _pendingTapAnchor = null;
      _pendingFurnitureTapItemId = null;
      _cameraTiltCandidate = false;
      _cameraTiltActive = false;
      if (_activePointers.isEmpty) {
        _multiTouchSequenceActive = false;
      }
      return;
    }

    final tapTarget = _pointerTravel <= 10 ? _pendingTapTarget : null;
    final tapAnchor = _pointerTravel <= 10 ? _pendingTapAnchor : null;
    final focusIdentity = _pointerTravel <= 10 ? _pendingFocusIdentity : null;
    final furnitureTapItemId = _pointerTravel <= 10
        ? _pendingFurnitureTapItemId
        : null;

    final isTap =
        _pointerTravel <= 10 &&
        _pointerClock.elapsed - _pointerDownTime <
            const Duration(milliseconds: 500);
    if (_activeRotationItemId != null) {
      _activeRotationItemId = null;
    } else if (_activeDragItemId != null) {
      if (!isTap && _pointerTravel > 10) {
        if (event != null) _updateDragPreview(event);
        if (_dragPreviewOrigin != null) {
          widget.controller.movePlacedItem(
            _activeDragItemId!,
            _dragPreviewOrigin!,
          );
        }
      }
      _activeDragItemId = null;
      _dragPreviewOrigin = null;
      _dragPreviewValid = true;
      _syncSceneWithController();
    } else if (_cameraTiltActive) {
      _settleTiltOnRelease(event);
    }
    final wasTilting = _cameraTiltActive;
    _pendingTapTarget = null;
    _pendingFurnitureTapItemId = null;
    _cameraTiltCandidate = false;
    _cameraTiltActive = false;
    if (!isTap || wasTilting) {
      _lastFurnitureTapId = null;
      return;
    }
    if (widget.canMoveFurniture) {
      _selectFurnitureOnDoubleTap(furnitureTapItemId);
    } else {
      _resolveRoomTapGesture(tapTarget, tapAnchor, focusIdentity);
    }
  }

  void _selectFurnitureOnDoubleTap(String? itemId) {
    if (itemId == null) {
      _lastFurnitureTapId = null;
      return;
    }
    final time = _pointerClock.elapsed;
    final position = Offset(_pointerLastX, _pointerLastY);
    if (_lastFurnitureTapId == itemId &&
        time - _lastFurnitureTapTime! <= _roomTapDoubleTapDebounce &&
        (position - _lastFurnitureTapPosition!).distance <= 40) {
      _lastFurnitureTapId = null;
      widget.controller.selectItem(itemId);
    } else {
      _lastFurnitureTapId = itemId;
      _lastFurnitureTapTime = time;
      _lastFurnitureTapPosition = position;
    }
  }

  void _beginCameraTiltCandidate(dynamic event) {
    _cameraTiltCandidate = true;
    _cameraTiltActive = false;
    // A tap must not interrupt an in-flight orientation. Only a real drag
    // takes over the camera, using the visible heading as its starting point.
    _yawAtDragStart = _currentCameraYaw;
    _pitchAtDragStart = _currentCameraPitch;
    _cameraTiltPointerStartX = _eventClientX(event);
    _cameraTiltPointerStartY = _eventClientY(event);
    _markTiltRest(Offset(_cameraTiltPointerStartX, _cameraTiltPointerStartY));
  }

  void _markTiltRest(Offset position) {
    _tiltRestPosition = position;
    _tiltRestTime = _tiltClock.elapsed;
    _tiltRestYaw = _cameraYaw;
    _tiltRestPitch = _cameraPitch;
  }

  void _settleTiltOnRelease(dynamic event) {
    if (event == null) {
      return;
    }
    final release = Offset(_eventClientX(event), _eventClientY(event));
    final restedFor = _tiltClock.elapsed - _tiltRestTime;
    // The finger had come to rest and only rolled slightly while lifting.
    if (restedFor > _tiltRestDuration &&
        (release - _tiltRestPosition).distance < _tiltLiftJitter) {
      _cameraYaw = _tiltRestYaw;
      _cameraPitch = _tiltRestPitch;
      _refreshCamera();
    }
  }

  void _updateCameraTilt(dynamic event) {
    // Only the good-night overlay holds a fixed shot.
    if (!_cameraTiltCandidate || widget.nightMode) {
      return;
    }

    final position = Offset(_eventClientX(event), _eventClientY(event));
    if (!_cameraTiltActive) {
      final travel =
          (position -
                  Offset(_cameraTiltPointerStartX, _cameraTiltPointerStartY))
              .distance;
      // A finger held still for a moment needs a deliberate move to turn.
      final heldStill = _tiltClock.elapsed - _tiltRestTime > _tiltRestDuration;
      final threshold = heldStill
          ? _cameraTiltHeldThreshold
          : _cameraTiltStartThreshold;
      if (travel < threshold) {
        return;
      }
      // Turn from here, so crossing the dead zone doesn't jump the view.
      _cameraTiltPointerStartX = position.dx;
      _cameraTiltPointerStartY = position.dy;
      _yawAtDragStart = _cameraYaw;
      _pitchAtDragStart = _cameraPitch;
    }
    final deltaX = position.dx - _cameraTiltPointerStartX;
    final deltaY = position.dy - _cameraTiltPointerStartY;

    _cameraTiltActive = true;
    _pendingTapTarget = null;
    _focusShortcuts.didNavigateManually();

    final requestedYaw =
        _yawAtDragStart -
        deltaX * _yawSensitivity * widget.cameraRotateSensitivity;
    _cameraYaw = normalizeRoomCameraYaw(requestedYaw);
    _cameraPitch =
        (_pitchAtDragStart +
                deltaY * _pitchSensitivity * widget.cameraRotateSensitivity)
            .clamp(_minLookPitch, _maxLookPitch)
            .toDouble();
    _refreshCamera();
    if ((position - _tiltRestPosition).distance >= _tiltLiftJitter) {
      _markTiltRest(position);
    }
  }

  void _updateCameraPan() {
    if (widget.nightMode) {
      _lastPanCentroid = null;
      return;
    }

    final centroid = _pointerCentroid(minPointers: 3);
    final lastCentroid = _lastPanCentroid;
    _lastPanCentroid = centroid;
    if (centroid == null || lastCentroid == null) {
      return;
    }

    final delta = centroid - lastCentroid;
    if (delta.distanceSquared < 0.01) {
      return;
    }

    final rightX = math.cos(_cameraYaw);
    final rightZ = math.sin(_cameraYaw);
    final forwardX = math.sin(_cameraYaw);
    final forwardZ = -math.cos(_cameraYaw);
    final panX =
        (-delta.dx * rightX + delta.dy * forwardX) * _cameraPanUnitsPerPixel;
    _focusShortcuts.didNavigateManually();
    final panZ =
        (-delta.dx * rightZ + delta.dy * forwardZ) * _cameraPanUnitsPerPixel;
    final from = three.Vector3(0, _eyeHeight, 0)..add(_cameraPanOffset);
    final to = from.clone()..add(three.Vector3(panX, 0, panZ));
    final safe = _cameraCollisions.move(from, to);
    _cameraPanOffset.setValues(safe.x, safe.y - _eyeHeight, safe.z);
    _refreshCamera();
  }

  void _updateCameraHeightPan() {
    if (widget.nightMode) {
      _lastPanCentroid = null;
      return;
    }

    final centroid = _pointerCentroid(minPointers: 4);
    final lastCentroid = _lastPanCentroid;
    _lastPanCentroid = centroid;
    if (centroid == null || lastCentroid == null) {
      return;
    }

    final delta = centroid - lastCentroid;
    if (delta.distanceSquared < 0.01) {
      return;
    }

    final currentOffsetY = _cameraPanOffset.y;
    final targetOffsetY =
        (currentOffsetY + delta.dy * _cameraHeightPanUnitsPerPixel)
            .clamp(_minCameraHeightOffset, _maxCameraHeightOffset)
            .toDouble();
    final from = three.Vector3(0, _eyeHeight, 0)..add(_cameraPanOffset);
    final to = from.clone()..y = _eyeHeight + targetOffsetY;
    final safe = _cameraCollisions.move(from, to);
    if (safe.distanceToSquared(from) > 1e-12) {
      _focusShortcuts.didNavigateManually();
      _cameraPanOffset.setValues(safe.x, safe.y - _eyeHeight, safe.z);
      _refreshCamera();
    }
  }

  Offset? _pointerCentroid({required int minPointers}) {
    if (_activePointerPositions.length < minPointers) {
      return null;
    }

    var x = 0.0;
    var y = 0.0;
    for (final position in _activePointerPositions.values) {
      x += position.dx;
      y += position.dy;
    }
    final count = _activePointerPositions.length;
    return Offset(x / count, y / count);
  }

  void _refreshCamera() {
    if (_threeJs == null) {
      return;
    }
    _configureCamera(_currentViewportSize());
  }

  void _syncSceneWithController() {
    if (!_sceneReady) {
      return;
    }

    _threeJs?.renderer?.shadowMap.needsUpdate = true;
    final currentIds = widget.controller.placedItems
        .map((item) => item.instanceId)
        .toSet();
    final sceneIds = _sceneFurniture.keys.toList();

    for (final instanceId in sceneIds) {
      if (!currentIds.contains(instanceId)) {
        _electricLamps.remove(instanceId);
        _lightRockers.remove(instanceId);
        _roomTapTargets.removeWhere(
          (object) => object.userData['lightId'] == instanceId,
        );
        final removed = _sceneFurniture.remove(instanceId);
        if (removed != null) {
          _threeJs!.scene.remove(removed.root);
        }
        final removedCollider = _furnitureColliderMeshes.remove(instanceId);
        if (removedCollider != null) {
          _threeJs!.scene.remove(removedCollider);
        }
      }
    }

    for (final item in widget.controller.placedItems) {
      _sceneFurniture.putIfAbsent(
        item.instanceId,
        () => _createSceneFurniture(item),
      );
      _furnitureColliderMeshes.putIfAbsent(item.instanceId, () {
        final mesh = _createColliderMesh();
        _threeJs!.scene.add(mesh);
        return mesh;
      });
    }

    for (final item in widget.controller.placedItems) {
      final isDragging = item.instanceId == _activeDragItemId;
      final previewOrigin = isDragging ? _dragPreviewOrigin : null;
      final isValid = isDragging
          ? _dragPreviewValid
          : (!widget.canMoveFurniture ||
                widget.controller.isPlacedItemValid(item.instanceId));
      _updateSceneFurniture(
        item,
        previewOrigin: previewOrigin,
        isDragging: isDragging,
        isValid: isValid,
      );
      _updateFurnitureCollider(item, previewOrigin ?? item.origin);
    }

    if (mounted) {
      setState(() {});
    }
    _publishSelectedScreenPosition();
  }

  three.Mesh _createColliderMesh({
    int color = 0x39d5e8,
    double opacity = 0.24,
  }) {
    final material = three.MeshBasicMaterial.fromMap({
      'color': color,
      'transparent': true,
      'opacity': opacity,
      'depthWrite': false,
    });
    return three.Mesh(three.BoxGeometry(1, 1, 1), material)..renderOrder = 20;
  }

  three.Mesh _createCameraColliderMesh() {
    final material = three.MeshBasicMaterial.fromMap({
      'color': 0xffc857,
      'transparent': true,
      'opacity': 0.32,
      'depthWrite': false,
      'depthTest': false,
      'wireframe': true,
      'side': three.DoubleSide,
    });
    return three.Mesh(
      three.SphereGeometry(_cameraColliderRadius, 16, 10),
      material,
    )..renderOrder = 21;
  }

  three.Line _createDebugCenterRay() {
    final geometry = three.BufferGeometry().setFromPoints([
      three.Vector3.zero(),
      three.Vector3(0, 0, -1),
    ]);
    final material = three.LineBasicMaterial.fromMap({
      'color': 0xff3b30,
      'transparent': true,
      'opacity': 0.9,
      'depthTest': false,
      'depthWrite': false,
    });
    return three.Line(geometry, material)..renderOrder = 22;
  }

  void _updateFurnitureCollider(PlacedRoomItem item, GridPoint origin) {
    final mesh = _furnitureColliderMeshes[item.instanceId];
    if (mesh == null) {
      return;
    }
    final box = widget.controller.placementBox(item.copyWith(origin: origin));
    mesh
      ..position.setValues(
        box.x - RoomEditorController.roomWidth / 2,
        (box.bottom + box.top) / 2,
        box.z - RoomEditorController.roomDepth / 2,
      )
      ..rotation.y = box.heading
      ..scale.setValues(
        box.halfWidth * 2,
        box.top - box.bottom,
        box.halfDepth * 2,
      )
      ..visible = widget.showFurnitureColliders;
  }

  void _updateCameraColliderMesh() {
    _cameraColliderMesh?.position.setFrom(_camera.position);
  }

  void _updateDebugCenterRay() {
    final line = _debugCenterRay;
    if (line == null || !widget.showFurnitureColliders) {
      return;
    }
    _camera.updateMatrixWorld(true);
    _raycaster.setFromCamera(three.Vector2.zero(), _camera);
    final colliderMeshes = <three.Object3D>[
      ..._furnitureColliderMeshes.values,
      ..._sofaColliderMeshes,
    ];
    final hits = colliderMeshes.isEmpty
        ? const <three.Intersection>[]
        : _raycaster.intersectObjects(colliderMeshes);
    final length = hits.isEmpty
        ? _debugCenterRayLength
        : math.min(hits.first.distance, _debugCenterRayLength);
    line
      ..position.setFrom(_camera.position)
      ..quaternion.setFrom(_camera.quaternion)
      ..scale.setValues(1, 1, length);
  }

  void _syncColliderVisibility() {
    for (final collider in _furnitureColliderMeshes.values) {
      collider.visible = widget.showFurnitureColliders;
    }
    for (final collider in _sofaColliderMeshes) {
      collider.visible = widget.showFurnitureColliders;
    }
    _cameraColliderMesh?.visible = widget.showFurnitureColliders;
    _debugCenterRay?.visible = widget.showFurnitureColliders;
    _updateDebugCenterRay();
  }

  void _publishSelectedScreenPosition() {
    if (widget.onSelectedScreenPositionChanged == null) {
      return;
    }

    final selectedItemId = widget.controller.selectedItemId;
    final sceneFurniture = selectedItemId == null
        ? null
        : _sceneFurniture[selectedItemId];
    final renderBox =
        _threeJs?.globalKey.currentContext?.findRenderObject() as RenderBox?;
    if (!_sceneReady || sceneFurniture == null || renderBox == null) {
      _notifySelectedScreenPosition(null);
      return;
    }

    _camera.updateMatrixWorld(true);
    final projected = sceneFurniture.root.position.clone()
      ..y =
          (widget.controller
                  .placementBox(
                    widget.controller.placedItemById(selectedItemId!)!,
                  )
                  .bottom +
              widget.controller
                  .placementBox(
                    widget.controller.placedItemById(selectedItemId)!,
                  )
                  .top) /
          2
      ..project(_camera);
    if (projected.z < -1 || projected.z > 1) {
      _notifySelectedScreenPosition(null);
      return;
    }

    final size = renderBox.size;
    final offset = Offset(
      (projected.x + 1) * 0.5 * size.width,
      (-projected.y + 1) * 0.5 * size.height,
    );
    _notifySelectedScreenPosition(offset);
  }

  void _notifySelectedScreenPosition(Offset? offset) {
    final last = _lastSelectedScreenPosition;
    if ((last == null && offset == null) ||
        (last != null && offset != null && (last - offset).distance < 1)) {
      return;
    }
    _lastSelectedScreenPosition = offset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      widget.onSelectedScreenPositionChanged?.call(offset);
    });
  }

  _SceneFurniture _createSceneFurniture(PlacedRoomItem item) {
    final definition = widget.controller.definitionFor(item.definitionId);
    final footprint = definition.footprintForRotation(0);

    final root = three.Group()..userData['itemId'] = item.instanceId;
    final selectionMaterial = three.MeshBasicMaterial.fromMap({
      'color': 0xffffff,
      'transparent': true,
      'opacity': 0.0,
      'depthWrite': false,
    });
    final selectionPlate =
        three.Mesh(
            three.BoxGeometry(
              footprint.width * RoomEditorController.cellSize * 0.9,
              0.05,
              footprint.depth * RoomEditorController.cellSize * 0.9,
            ),
            selectionMaterial,
          )
          ..position.y = 0.03
          ..renderOrder = 8;
    final visualRoot = _buildFurnitureVisual(definition);
    root.add(selectionPlate);
    root.add(visualRoot);
    if (definition.visualKind == RoomItemVisualKind.floorLamp) {
      final bounds = three.BoundingBox().setFromObject(visualRoot);
      final lamp = three.PointLight(0xffd8a0, .35, 6, 2)
        ..position.setValues(
          (bounds.min.x + bounds.max.x) / 2,
          bounds.max.y - .12,
          (bounds.min.z + bounds.max.z) / 2,
        );
      _electricLamps[item.instanceId] = lamp;
      root.add(lamp);
      // The lamp itself is the tap target; a separate floating wall rocker
      // beside movable furniture has no physical support.
      _syncRoomLighting();
    }
    _threeJs!.scene.add(root);

    return _SceneFurniture(
      itemId: item.instanceId,
      root: root,
      visualRoot: visualRoot,
      selectionMaterial: selectionMaterial,
    );
  }

  void _updateSceneFurniture(
    PlacedRoomItem item, {
    GridPoint? previewOrigin,
    required bool isDragging,
    required bool isValid,
  }) {
    final sceneFurniture = _sceneFurniture[item.instanceId];
    if (sceneFurniture == null) {
      return;
    }

    final activeOrigin = previewOrigin ?? item.origin;
    final position = _gridOriginToWorld(
      definitionId: item.definitionId,
      origin: activeOrigin,
    );

    sceneFurniture.root.position.setValues(
      position.x,
      item.elevation,
      position.z,
    );
    sceneFurniture.root.rotation.y = item.rotationDegrees * math.pi / 180;

    final isSelected =
        widget.controller.selectedItemId == item.instanceId || isDragging;
    final darkenVisual = widget.canMoveFurniture && isSelected;
    sceneFurniture.selectionMaterial.color = three.Color.fromHex32(
      isValid ? (isSelected ? 0xe5b892 : 0xffffff) : 0xd76b60,
    );
    // A basic-material fill remains bright even in an unlit room. Keep normal
    // movement clear; only a rejected placement needs a faint red warning.
    sceneFurniture.selectionMaterial.opacity = isValid ? 0.0 : 0.16;
    _setFurnitureVisualDarkened(sceneFurniture.visualRoot, darkenVisual);
  }

  void _setFurnitureVisualDarkened(three.Object3D root, bool darkened) {
    root.traverse((object) {
      if (object is! three.Mesh || object.material == null) {
        return;
      }
      final material = object.material!;
      final baseColor =
          material.userData['roomBaseColor'] as int? ?? material.color.getHex();
      material.userData['roomBaseColor'] = baseColor;
      material.color = three.Color.fromHex32(
        darkened ? _scaledHexColor(baseColor, 0.42) : baseColor,
      );
      material.needsUpdate = true;
    });
  }

  int _scaledHexColor(int color, double scale) {
    final r = (((color >> 16) & 0xff) * scale).round().clamp(0, 255);
    final g = (((color >> 8) & 0xff) * scale).round().clamp(0, 255);
    final b = ((color & 0xff) * scale).round().clamp(0, 255);
    return (r << 16) | (g << 8) | b;
  }

  _SceneFurniture? _resolveSceneFurniture(three.Object3D? object) {
    var current = object;
    while (current != null) {
      final value = current.userData['itemId'];
      if (value is String) {
        return _sceneFurniture[value];
      }
      current = current.parent;
    }
    return null;
  }

  _RoomTapTarget? _resolveRoomTapTarget(three.Object3D? object) {
    var current = object;
    while (current != null) {
      final value = current.userData['roomTapTarget'];
      if (value is _RoomTapTarget) {
        return value;
      }
      current = current.parent;
    }
    return null;
  }

  _RoomTapTarget? _tapTargetForDefinition(RoomItemDefinition definition) {
    return switch (definition.visualKind) {
      RoomItemVisualKind.bed => _RoomTapTarget.bed,
      RoomItemVisualKind.vanity => _RoomTapTarget.desk,
      RoomItemVisualKind.floorLamp => _RoomTapTarget.lightSwitch,
      _ => null,
    };
  }

  void _resolveRoomTapGesture(
    _RoomTapTarget? target, [
    three.Vector3? anchor,
    String? focusIdentity,
  ]) {
    if (!widget.gesturesEnabled) return;
    if (!_delaysRoomTapActions) {
      _handleRoomTapTarget(target, anchor, focusIdentity);
      return;
    }

    if (_pendingRoomTapTimer?.isActive ?? false) {
      _cancelPendingRoomTap();
      widget.onDoubleTapRoom?.call();
      return;
    }

    _pendingRoomTapTimer = Timer(_roomTapDoubleTapDebounce, () {
      _pendingRoomTapTimer = null;
      if (!mounted || !widget.gesturesEnabled) {
        return;
      }
      _handleRoomTapTarget(target, anchor, focusIdentity);
    });
  }

  void _cancelPendingRoomTap() {
    _pendingRoomTapTimer?.cancel();
    _pendingRoomTapTimer = null;
  }

  void _handleRoomTapTarget(
    _RoomTapTarget? target, [
    three.Vector3? anchor,
    String? focusIdentity,
  ]) {
    if (target == null) {
      return;
    }
    if (target == _RoomTapTarget.lightSwitch) {
      if (focusIdentity != null) {
        unawaited(_requestLightToggle(focusIdentity, anchor));
      }
      return;
    }
    if (target != _RoomTapTarget.radio && target != _RoomTapTarget.window) {
      final isFocused = switch (target) {
        _RoomTapTarget.window => widget.outsideView,
        _RoomTapTarget.desk => widget.deskFocused,
        _RoomTapTarget.bed => widget.nightMode,
        _RoomTapTarget.radio || _RoomTapTarget.lightSwitch => false,
      };
      if (!_focusShortcuts.shouldFocus((
        target,
        focusIdentity ?? target.name,
      ), isFocused: isFocused)) {
        return;
      }
    }
    _focusAnchor = anchor?.clone();
    switch (target) {
      case _RoomTapTarget.lightSwitch:
        return;
      case _RoomTapTarget.desk:
        if (widget.deskFocused && !widget.nightMode) {
          _cameraShortcutPending = true;
          _configureCamera(_currentViewportSize());
        }
        widget.onTapDesk?.call();
        return;
      case _RoomTapTarget.bed:
        if (widget.nightMode) {
          _cameraShortcutPending = true;
          _configureCamera(_currentViewportSize());
        }
        widget.onTapBed?.call();
        return;
      case _RoomTapTarget.radio:
        widget.onTapRadio?.call();
        return;
      case _RoomTapTarget.window:
        if (!widget.nightMode) {
          if (widget.outsideView) {
            _cameraShortcutPending = true;
            _configureCamera(_currentViewportSize());
          }
          widget.onTapWindow?.call();
        }
        return;
    }
  }

  void _recordPointerPosition(dynamic event, {required bool isDown}) {
    final x = _eventClientX(event);
    final y = _eventClientY(event);
    if (isDown) {
      _pointerDownX = x;
      _pointerDownY = y;
    }
    _pointerLastX = x;
    _pointerLastY = y;
  }

  double get _pointerTravel {
    final dx = _pointerLastX - _pointerDownX;
    final dy = _pointerLastY - _pointerDownY;
    return math.sqrt(dx * dx + dy * dy);
  }

  void _updatePointer(dynamic event) {
    final threeJs = _threeJs;
    if (threeJs == null) {
      return;
    }

    final box =
        threeJs.globalKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      return;
    }

    final width = box.size.width;
    final height = box.size.height;
    if (width <= 0 || height <= 0) {
      return;
    }

    // Peripherals has already converted clientX/clientY to renderer-local
    // coordinates. Converting them a second time shifts the hit below the tap.
    final localPosition = Offset(_eventClientX(event), _eventClientY(event));
    _pointer.x = localPosition.dx / width * 2 - 1;
    _pointer.y = -(localPosition.dy / height) * 2 + 1;
  }

  double _eventClientX(dynamic event) => (event.clientX as num).toDouble();

  double _eventClientY(dynamic event) => (event.clientY as num).toDouble();

  GridPoint _worldToGridOrigin({
    required String definitionId,
    required double rotationDegrees,
    required double x,
    required double z,
  }) {
    final definition = widget.controller.definitionFor(definitionId);
    return widget.controller.clampOrigin(
      definitionId,
      0,
      GridPoint(
        x + RoomEditorController.roomWidth / 2 - definition.width / 2,
        z + RoomEditorController.roomDepth / 2 - definition.depth / 2,
      ),
      rotationDegrees: rotationDegrees,
    );
  }

  three.Vector3 _gridOriginToWorld({
    required String definitionId,
    required GridPoint origin,
  }) {
    final definition = widget.controller.definitionFor(definitionId);
    return three.Vector3(
      origin.x + definition.width / 2 - RoomEditorController.roomWidth / 2,
      0,
      origin.z + definition.depth / 2 - RoomEditorController.roomDepth / 2,
    );
  }

  // Geometry lives in furniture_models.dart so the shop's 3D previews build the
  // exact same pieces this room places.
  three.Group _buildFurnitureVisual(RoomItemDefinition definition) {
    return buildFurnitureVisualFor(definition);
  }

  three.Mesh _box({
    required double width,
    required double height,
    required double depth,
    required Color color,
    double x = 0,
    double y = 0,
    double z = 0,
    bool castShadow = true,
    bool receiveShadow = true,
  }) {
    return furnitureBox(
      width: width,
      height: height,
      depth: depth,
      color: color,
      x: x,
      y: y,
      z: z,
      castShadow: castShadow,
      receiveShadow: receiveShadow,
    );
  }

  int _hex(Color color) => furnitureHex(color);

  Future<void> _yieldSceneStep() => Future<void>.delayed(Duration.zero);

  void _syncSceneVisibility() {
    if (!_renderActive) {
      _dismissLightControl();
      _sceneStartTimer?.cancel();
      _sceneStartTimer = null;
    }
    final threeJs = _threeJs;
    if (threeJs == null) {
      if (_renderActive) _scheduleSceneBootstrap();
      return;
    }

    threeJs.visible = _renderActive;
    final ticker = threeJs.ticker;
    if (!_renderActive) {
      ticker?.stop();
      _renderBudget.reset();
    } else if (ticker != null && !ticker.isActive) {
      threeJs.clock.getDelta();
      _renderBudget.reset();
      ticker.start();
    }
  }
}

class _SkyLook {
  const _SkyLook({
    required this.zenith,
    required this.horizon,
    required this.horizonGlow,
    required this.sun,
    required this.moon,
    required this.isNight,
    required this.twilightStrength,
    required this.celestialOpacity,
    required this.clouds,
    required this.cloudColor,
    required this.cloudShadow,
    required this.cloudOpacity,
    required this.rain,
    required this.daylight,
  });

  final int zenith;
  final int horizon;
  final int horizonGlow;
  final int sun;
  final int moon;
  final bool isNight;
  final double twilightStrength;
  final double celestialOpacity;
  final int clouds;
  final int cloudColor;
  final int cloudShadow;
  final double cloudOpacity;
  final bool rain;
  final double daylight;
}

class _SceneFurniture {
  const _SceneFurniture({
    required this.itemId,
    required this.root,
    required this.visualRoot,
    required this.selectionMaterial,
  });

  final String itemId;
  final three.Group root;
  final three.Group visualRoot;
  final three.MeshBasicMaterial selectionMaterial;
}

class _RoomScenePlaceholder extends StatelessWidget {
  const _RoomScenePlaceholder();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A1513), Color(0xFF110E0C)],
        ),
      ),
      child: Center(
        child: Container(
          width: 220,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
            color: const Color(0xFF201916).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x44000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: Color(0xFFF0C6A9),
                ),
              ),
              SizedBox(height: 14),
              Text(
                'Preparing your room',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'The scene loads in the background so the rest of the app stays responsive.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFD8C3B5),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
