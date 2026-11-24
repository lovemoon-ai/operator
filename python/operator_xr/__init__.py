"""Python-first Operator XR SDK."""

from importlib.metadata import PackageNotFoundError, version as _dist_version

try:
    __version__ = _dist_version("operator-xr")
except PackageNotFoundError:  # running from a source tree that was never installed
    __version__ = "0+unknown"

from . import xr_bridge
from .models import (
    BodyState,
    BridgeStats,
    FrameSnapshot,
    HostClock,
    InputEvent,
    MediaFrame,
    ControllerInput,
    ControllerPair,
    ControllerState,
    HandPair,
    HandState,
    Joint,
    MotionTrackerState,
    Pose,
    UiCapture,
    UiCaptureSide,
    XR_STATE_UI_CAPTURE_CAPABILITY,
    XrFrame,
)
from .session import BridgeConfig, VideoFeedConfig, XrSession
from .capture import (
    CAPTURE_STREAM_NAMES,
    CAPTURE_STREAMS_CAPABILITY,
    CaptureStream,
    CaptureStreamsConfig,
    LocalTask,
    LocalTaskControl,
    LocalTaskStatus,
    StreamControl,
    StreamStatus,
    StreamsControl,
    StreamsStatus,
    XrCapture,
    stream_capability,
)
from .robot_assets import RobotModelAsset, RobotAssetServer
from .robot import EndEffectorTarget, JointTarget, Robot, RobotState
from .retargeting import PoseDeltaRetargeter, Retargeter
from .ik import CallableIK, DampedLeastSquaresIK, IKSolver
from .protocol.retargeting import RetargetingRequest, RetargetingResult
from .blueprint import (
    BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY,
    BLUEPRINT_HAND_OPS_CAPABILITY,
    Blueprint,
    BlueprintClient,
    BlueprintComponent,
    BlueprintEvent,
    BlueprintState,
    BlueprintTransform,
)

__all__ = [
    "__version__",
    "xr_bridge",
    "XrSession",
    "FrameSnapshot",
    "HostClock",
    "InputEvent",
    "MediaFrame",
    "RobotModelAsset",
    "RobotAssetServer",
    "BridgeConfig",
    "VideoFeedConfig",
    "CAPTURE_STREAM_NAMES",
    "CAPTURE_STREAMS_CAPABILITY",
    "CaptureStream",
    "CaptureStreamsConfig",
    "LocalTask",
    "LocalTaskControl",
    "LocalTaskStatus",
    "StreamControl",
    "StreamStatus",
    "StreamsControl",
    "StreamsStatus",
    "XrCapture",
    "stream_capability",
    "XrFrame",
    "UiCapture",
    "UiCaptureSide",
    "XR_STATE_UI_CAPTURE_CAPABILITY",
    "Pose",
    "ControllerInput",
    "ControllerState",
    "ControllerPair",
    "HandState",
    "HandPair",
    "Joint",
    "BodyState",
    "MotionTrackerState",
    "BridgeStats",
    "Robot",
    "RobotState",
    "EndEffectorTarget",
    "JointTarget",
    "Retargeter",
    "PoseDeltaRetargeter",
    "IKSolver",
    "CallableIK",
    "DampedLeastSquaresIK",
    "RetargetingRequest",
    "RetargetingResult",
    "BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY",
    "BLUEPRINT_HAND_OPS_CAPABILITY",
    "Blueprint",
    "BlueprintClient",
    "BlueprintComponent",
    "BlueprintEvent",
    "BlueprintState",
    "BlueprintTransform",
]
