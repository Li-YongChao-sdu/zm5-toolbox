"""可单独启动的法宝跨阶合成窗口，不导入或修改主GUI。"""
import json
from pathlib import Path
import queue
import threading
import tkinter as tk
from tkinter import ttk, filedialog, messagebox
from tkinter.scrolledtext import ScrolledText

from core import DLCError, Session


class App:
    def __init__(self, root, app_dir, journal_dir=None):
        self.root = root
        self.app_dir = Path(app_dir)
        self.session = Session(app_dir, journal_dir or Path(__file__).parent / "records")
        self.events = queue.Queue()
        self.busy = False
        self.closing = False
        self.account_files = {}
        self.rows = {}
        self.slot_labels = {}
        self.context_ready = False
        self.account = tk.StringVar()
        self.slot = tk.StringVar()
        self.player = tk.StringVar(value="1P")
        self.only_available = tk.BooleanVar(value=True)
        self.status = tk.StringVar(value="请选择账号并连接；连接和读取存档均不会执行合成。")
        root.title("法宝跨阶合成 · 独立DLC")
        root.geometry("1040x740")
        root.minsize(760, 540)
        root.columnconfigure(0, weight=1)
        root.rowconfigure(2, weight=1)

        top = ttk.LabelFrame(root, text="账号与存档", padding=8)
        top.grid(row=0, column=0, sticky="ew", padx=10, pady=(10, 5))
        top.columnconfigure(1, weight=1)
        ttk.Label(top, text="账号文件").grid(row=0, column=0, padx=(0, 7))
        self.account_combo = ttk.Combobox(top, textvariable=self.account, state="readonly", width=28)
        self.account_combo.grid(row=0, column=1, sticky="ew")
        self.account_combo.bind("<<ComboboxSelected>>", self.account_changed)
        self.browse_button = ttk.Button(top, text="选择账号JSON…", command=self.browse)
        self.browse_button.grid(row=0, column=2, padx=6)
        self.connect_button = ttk.Button(top, text="连接 / 刷新存档列表", command=self.connect)
        self.connect_button.grid(row=0, column=3)
        ttk.Label(top, text="存档").grid(row=1, column=0, pady=(8, 0), sticky="w")
        self.slot_combo = ttk.Combobox(top, textvariable=self.slot, state="disabled", width=40)
        self.slot_combo.grid(row=1, column=1, sticky="ew", pady=(8, 0))
        self.slot_combo.bind("<<ComboboxSelected>>", self.slot_changed)
        self.refresh_button = ttk.Button(top, text="读取法宝与材料", command=self.refresh)
        self.refresh_button.grid(row=1, column=2, padx=6, pady=(8, 0))
        self.actor_combo = ttk.Combobox(top, textvariable=self.player, values=("1P", "2P"), state="disabled", width=8)
        self.actor_combo.grid(row=1, column=3, sticky="w", pady=(8, 0))
        self.actor_combo.bind("<<ComboboxSelected>>", lambda _: self.render())

        tools = ttk.Frame(root)
        tools.grid(row=1, column=0, sticky="ew", padx=12, pady=5)
        tools.columnconfigure(0, weight=1)
        ttk.Label(tools, text="所选角色没有同系列法宝时，才能尝试直接合成高阶。").grid(row=0, column=0, sticky="w")
        self.filter_check = ttk.Checkbutton(tools, text="仅显示材料足够且未拥有的目标", variable=self.only_available, command=self.render)
        self.filter_check.grid(row=1, column=0, sticky="w", pady=(4, 0))

        panel = ttk.Frame(root)
        panel.grid(row=2, column=0, sticky="nsew", padx=10)
        panel.rowconfigure(0, weight=1)
        panel.columnconfigure(0, weight=1)
        self.tree = ttk.Treeview(panel, columns=("name", "rank", "materials", "state", "tested"), show="headings", selectmode="browse")
        for col, label, width in (("name", "目标法宝", 170), ("rank", "阶数", 55),
                                  ("materials", "背包持有 / 本次消耗", 280), ("state", "条件", 245),
                                  ("tested", "实测范围", 115)):
            self.tree.heading(col, text=label)
            self.tree.column(col, width=width, minwidth=45, stretch=col in ("materials", "state"))
        self.tree.grid(row=0, column=0, sticky="nsew")
        ybar = ttk.Scrollbar(panel, orient="vertical", command=self.tree.yview)
        ybar.grid(row=0, column=1, sticky="ns")
        xbar = ttk.Scrollbar(panel, orient="horizontal", command=self.tree.xview)
        xbar.grid(row=1, column=0, sticky="ew")
        self.tree.configure(yscrollcommand=ybar.set, xscrollcommand=xbar.set)
        self.tree.tag_configure("blocked", foreground="#777777")
        self.tree.bind("<<TreeviewSelect>>", lambda _: self.selection_changed())

        detail_panel = ttk.LabelFrame(root, text="选中目标", padding=7)
        detail_panel.grid(row=3, column=0, sticky="ew", padx=10, pady=6)
        detail_panel.columnconfigure(0, weight=1)
        self.detail = ScrolledText(detail_panel, height=5, wrap="word", state="disabled")
        self.detail.grid(row=0, column=0, sticky="ew")
        action = ttk.Frame(root)
        action.grid(row=4, column=0, sticky="ew", padx=10, pady=3)
        action.columnconfigure(0, weight=1)
        self.status_label = ttk.Label(action, textvariable=self.status, wraplength=650)
        self.status_label.grid(row=0, column=0, sticky="w")
        self.compose_button = ttk.Button(action, text="确认目标并合成一次", command=self.compose)
        self.compose_button.grid(row=0, column=1, padx=(8, 0), sticky="e")
        log_panel = ttk.LabelFrame(root, text="结果", padding=5)
        log_panel.grid(row=5, column=0, sticky="ew", padx=10, pady=(5, 10))
        log_panel.columnconfigure(0, weight=1)
        self.log_box = ScrolledText(log_panel, height=5, wrap="word", state="disabled")
        self.log_box.grid(row=0, column=0, sticky="ew")
        self.log("已实测成功的目标：二阶兵魂天书、六阶两仪伞；其他目标尚未逐项实测，以服务器结果为准。")
        self.load_account_choices()
        self.update_controls()
        root.bind("<Configure>", self.resized)
        root.protocol("WM_DELETE_WINDOW", self.close)
        self.poll_id = root.after(100, self.drain)

    def resized(self, event):
        if event.widget is self.root:
            self.status_label.configure(wraplength=max(300, event.width - 245))

    def load_account_choices(self):
        folder = self.app_dir / "accounts"
        self.account_files = {p.stem: p for p in sorted(folder.glob("*.json"))}
        self.account_combo.configure(values=list(self.account_files))
        # 不预选测试账号，不保存新的Cookie或账号副本。

    def log(self, text):
        self.log_box.configure(state="normal")
        self.log_box.insert("end", text + "\n")
        self.log_box.see("end")
        self.log_box.configure(state="disabled")

    def set_detail(self, text):
        self.detail.configure(state="normal")
        self.detail.delete("1.0", "end")
        self.detail.insert("1.0", text)
        self.detail.configure(state="disabled")

    def invalidate(self):
        self.context_ready = False
        self.tree.delete(*self.tree.get_children())
        self.rows.clear()
        self.set_detail("")
        self.update_controls()

    def account_changed(self, _event=None):
        self.slot.set("")
        self.slot_labels.clear()
        self.slot_combo.configure(values=())
        self.invalidate()
        self.status.set("账号已切换，请重新连接。")

    def slot_changed(self, _event=None):
        self.invalidate()
        self.status.set("槽位已切换，请读取法宝与材料。")

    def browse(self):
        path = filedialog.askopenfilename(parent=self.root, title="选择工具箱保存或导出的账号JSON", filetypes=(("账号JSON", "*.json"),))
        if not path:
            return
        path = Path(path)
        label = path.name + "（外部文件）"
        self.account_files[label] = path
        self.account_combo.configure(values=list(self.account_files))
        self.account.set(label)
        self.account_changed()

    def update_controls(self):
        active = not self.busy and not self.closing
        self.account_combo.configure(state="readonly" if active else "disabled")
        for button in (self.browse_button, self.connect_button):
            button.configure(state="normal" if active else "disabled")
        self.slot_combo.configure(state="readonly" if active and self.slot_labels else "disabled")
        self.refresh_button.configure(state="normal" if active and self.slot_labels else "disabled")
        self.actor_combo.configure(state="readonly" if active and self.context_ready else "disabled")
        self.filter_check.configure(state="normal" if active else "disabled")
        selected = self.selected()
        pending = True
        if self.context_ready:
            try:
                pending = bool(self.session.journal.pending(self.session.account_key, self.session.slot))
            except DLCError:
                pending = True
        self.compose_button.configure(state="normal" if active and self.context_ready and selected and selected.allowed and not pending else "disabled")

    def worker(self, action, success):
        if self.busy:
            return
        self.busy = True
        self.update_controls()
        def run():
            try:
                self.events.put((True, action(), success))
            except Exception as exc:
                text = str(exc) if isinstance(exc, DLCError) else f"操作未完成（{type(exc).__name__}），请重新查询；未自动重试。"
                self.events.put((False, text, success))
        threading.Thread(target=run, daemon=True).start()

    def drain(self):
        try:
            while True:
                ok, value, callback = self.events.get_nowait()
                self.busy = False
                if self.closing:
                    self.finish_close()
                    return
                if ok:
                    callback(value)
                else:
                    self.context_ready = False
                    self.status.set(value)
                    self.log(value)
                    messagebox.showerror("操作未完成", value, parent=self.root)
                self.update_controls()
        except queue.Empty:
            pass
        if self.closing and not self.busy:
            self.finish_close()
            return
        self.poll_id = self.root.after(100, self.drain)

    def connect(self):
        path = self.account_files.get(self.account.get())
        if not path:
            messagebox.showinfo("选择账号", "请先选择已有账号，或选择导出的账号JSON。", parent=self.root)
            return
        self.invalidate()
        self.slot_labels.clear()
        self.slot.set("")
        self.status.set("正在连接并查询存档；不会执行合成。")
        def done(result):
            records, preferred = result
            all_labels = []
            for r in records:
                slot = r.get("index")
                if type(slot) is not int or not 0 <= slot <= 7:
                    continue
                roles = [f"{p.get('name') or '角色'} Lv{p.get('level', '?')}" for p in (r.get("p1"), r.get("p2")) if isinstance(p, dict) and p]
                state = {0: "空", 1: "有角色", 3: "冻结"}.get(r.get("status"), "未知")
                label = f"槽{slot}：{' + '.join(roles) or '无角色'} [{state}]"
                all_labels.append(label)
                if r.get("status") == 1 and roles:
                    self.slot_labels[label] = slot
            self.slot_combo.configure(values=list(self.slot_labels))
            chosen = next((label for label, n in self.slot_labels.items() if n == preferred), next(iter(self.slot_labels), ""))
            self.slot.set(chosen)
            self.status.set("存档列表已读取，请选择槽位，再读取法宝与材料。")
            self.log("存档列表：\n" + "\n".join(all_labels))
        self.worker(lambda: self.session.login(path), done)

    def refresh(self):
        slot = self.slot_labels.get(self.slot.get())
        if slot is None:
            return
        self.invalidate()
        self.status.set("正在读取当前存档及法宝材料。")
        def run():
            info = self.session.refresh(slot)
            resolved = self.session.reconcile()
            return info, resolved
        def done(result):
            info, resolved = result
            values = ("1P", "2P") if info.get("p2") else ("1P",)
            self.actor_combo.configure(values=values)
            if self.player.get() not in values:
                self.player.set("1P")
            self.context_ready = True
            self.render()
            if resolved:
                self.log("已只读核对先前请求成功：" + "、".join(resolved))
            if self.session.journal.pending(self.session.account_key, self.session.slot):
                self.status.set("该存档有尚未核对完成的请求，已停止合成；可继续只读查询。")
        self.worker(run, done)

    def render(self):
        if not self.context_ready:
            return
        self.tree.delete(*self.tree.get_children())
        self.rows.clear()
        try:
            rows = self.session.catalog.candidates(self.session.info, 0 if self.player.get() == "1P" else 1)
            visible = [r for r in rows if r.allowed or not self.only_available.get()]
            for row in visible:
                key = str(row.target_id)
                self.rows[key] = row
                self.tree.insert("", "end", iid=key, values=(row.name, row.order, row.cost_text(), row.reason or "可尝试合成", "已实测成功" if row.tested else "未逐项实测"), tags=() if row.allowed else ("blocked",))
            self.set_detail("请选择目标查看消耗。" if visible else "当前没有可尝试的目标。可取消筛选查看同系列法宝及材料不足的原因。")
            self.status.set(f"槽{self.session.slot} · {self.player.get()}：{sum(r.allowed for r in rows)}个可尝试目标。仅统计背包材料，不自动取仓库、购买或升级已有法宝。")
        except DLCError as exc:
            self.context_ready = False
            self.status.set(str(exc))
        self.update_controls()

    def selected(self):
        selection = self.tree.selection()
        return self.rows.get(selection[0]) if selection else None

    def selection_changed(self):
        row = self.selected()
        if row:
            cost = "\n".join(f"{m.name}：本次消耗{m.need}，背包有{m.have}" for m in row.materials)
            proof = "该目标已有跨阶合成成功记录。" if row.tested else "该目标尚未逐项实测，是否允许以服务器结果为准。"
            self.set_detail(f"{row.name}（{row.order}阶） → {row.player + 1}P\n{cost}\n{row.reason or '所选角色尚无同系列法宝。'}\n{proof}")
        self.update_controls()

    def compose(self):
        row = self.selected()
        if not row or not row.allowed or self.busy or not self.context_ready:
            return
        cost = "\n".join(f"{m.name} × {m.need}" for m in row.materials)
        text = (f"存档槽{self.session.slot}，{row.player + 1}P\n目标：{row.name}\n\n消耗：\n{cost}\n\n"
                "仅提交一次材料合成请求，不装备、不购买、不连续升阶。\n确认合成？")
        if not messagebox.askyesno("确认本次合成", text, parent=self.root):
            return
        self.status.set("正在重新核对存档、材料及归属，然后提交一次合成。")
        def done(result):
            text, path = result
            self.log(text + f"\n本地记录：{path.name}")
            self.render()
            self.status.set(text)
            messagebox.showinfo("合成结果", text, parent=self.root)
        self.worker(lambda: self.session.compose(row), done)

    def close(self):
        self.closing = True
        if self.busy:
            # 隐藏窗口，当前请求只处理已有回包与记录；不重开窗口或启动新任务。
            self.root.withdraw()
            self.update_controls()
        else:
            self.finish_close()

    def finish_close(self):
        self.session.close()
        if self.poll_id:
            self.root.after_cancel(self.poll_id)
            self.poll_id = None
        self.root.destroy()


def main(app_dir, self_test=False):
    import tempfile
    root = tk.Tk()
    if self_test:
        root.withdraw()
        with tempfile.TemporaryDirectory() as folder:
            app = App(root, app_dir, journal_dir=folder)
            root.geometry("760x540")
            root.update_idletasks()
            assert str(app.compose_button["state"]) == "disabled"
            assert app.tree.cget("xscrollcommand") and app.tree.cget("yscrollcommand")
            assert app.only_available.get() and not app.context_ready and not app.account.get()
            app.close()
        print("GUI启动检查通过：默认不连接、不合成，滚动条与底部操作区已创建。")
    else:
        App(root, app_dir)
        root.mainloop()
