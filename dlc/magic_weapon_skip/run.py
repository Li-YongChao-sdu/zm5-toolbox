"""启动独立DLC；不会启动主GUI或自动执行合成。"""
import argparse
import sys

sys.dont_write_bytecode = True


def main():
    parser = argparse.ArgumentParser(description="法宝跨阶合成 · 独立DLC")
    parser.add_argument("--toolbox-dir", help="工具箱根目录或app目录；放在工具箱dlc目录时自动识别")
    parser.add_argument("--self-test-ui", action="store_true", help="离线、隐藏窗口启动检查；不登录游戏")
    args = parser.parse_args()
    from core import DLCError, find_app_dir
    try:
        app_dir = find_app_dir(args.toolbox_dir)
        from magic_weapon_dlc import main as gui_main
        gui_main(app_dir, args.self_test_ui)
        return 0
    except DLCError as exc:
        print(str(exc))
        return 1
    except Exception as exc:
        print(f"DLC启动失败（{type(exc).__name__}），请检查Python、Tk及工具箱依赖。")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
