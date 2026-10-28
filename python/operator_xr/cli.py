"""`operator` command line: run the host-side services an app connects to."""

from __future__ import annotations

import argparse
import logging

from . import __version__
from .services import retargeting as retargeting_service

SERVICES = {"retargeting": retargeting_service}


def _add_relay_arguments(relay: argparse.ArgumentParser) -> None:
    relay.add_argument(
        "--robot",
        action="append",
        required=True,
        metavar="NAME=HOST[:PORT][#FEED]",
        help="an XrSession robot program to relay to (repeat for each robot; "
        "the first one starts focused)",
    )
    relay.add_argument("--name", default="operator-relay", help="name the headset discovers")
    relay.add_argument("--pose-port", type=int, default=63901)
    relay.add_argument("--discovery-port", type=int, default=63900)
    relay.add_argument("--pose-udp-port", type=int, default=63902)
    relay.add_argument("--telemetry-port", type=int, default=63903)
    relay.add_argument("--video-port", type=int, default=12345)
    relay.add_argument("--asset-port", type=int, default=0, help="robot asset proxy port (0: any)")
    relay.add_argument(
        "--focus-button",
        default="left:by_button",
        help="HAND:INPUT that moves focus to the next robot, or 'none' (default: left:by_button, the Y button)",
    )
    relay.add_argument(
        "--sync",
        action="store_true",
        help="add 'all robots' to the focus cycle: every robot follows the operator",
    )
    relay.add_argument(
        "--initial-focus",
        default=None,
        help="robot name to focus first, or '*' for all robots (needs --sync)",
    )
    relay.add_argument(
        "--view",
        choices=("focused", "all"),
        default="focused",
        help="headset shows the focused robot's UI, or every robot side by side",
    )
    relay.add_argument("--spacing", type=float, default=1.0, help="metres between robots in --view all")
    relay.add_argument("--log-level", default="info")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="operator", description="Operator host-side services"
    )
    parser.add_argument(
        "--version", action="version", version=f"%(prog)s {__version__}"
    )
    subparsers = parser.add_subparsers(dest="command", required=True)
    serve = subparsers.add_parser("serve", help="serve one Operator service")
    serve.add_argument(
        "--service",
        choices=sorted(SERVICES),
        default="retargeting",
        help="which service to run (default: retargeting)",
    )
    retargeting_service.add_arguments(serve)
    relay = subparsers.add_parser(
        "relay", help="let one headset operate several XrSession robots (1:N)"
    )
    _add_relay_arguments(relay)
    return parser


def _relay_options(args: argparse.Namespace) -> dict:
    if args.focus_button.lower() == "none":
        focus_hand, focus_input = "left", None
    else:
        focus_hand, sep, focus_input = args.focus_button.partition(":")
        if not sep or focus_hand not in {"left", "right"} or not focus_input:
            raise SystemExit("--focus-button must be HAND:INPUT (e.g. left:by_button) or 'none'")
    return {
        "name": args.name,
        "pose_port": args.pose_port,
        "discovery_port": args.discovery_port,
        "pose_udp_port": args.pose_udp_port,
        "telemetry_port": args.telemetry_port,
        "video_port": args.video_port,
        "asset_port": args.asset_port,
        "focus_hand": focus_hand,
        "focus_input": focus_input,
        "sync": args.sync,
        "initial_focus": args.initial_focus,
        "view": args.view,
        "spacing": args.spacing,
    }


def main(argv: list[str] | None = None) -> None:
    args = build_parser().parse_args(argv)
    if args.command == "relay":
        from . import relay

        logging.basicConfig(
            level=getattr(logging, str(args.log_level).upper(), logging.INFO),
            format="%(asctime)s %(name)s %(levelname)s %(message)s",
        )
        relay.serve(args.robot, **_relay_options(args))
        return
    service = SERVICES[args.service]
    service.serve(host=args.host, port=args.port, log_level=args.log_level)


if __name__ == "__main__":  # `python -m operator_xr.cli`
    main()
