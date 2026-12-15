"""限时活动中的上古丹方控制面板。"""
from pathlib import Path
import tkinter as tk
from tkinter import ttk,messagebox
from ancient_formula import table

class SeasonalCraftPanel:
    def __init__(self,app,parent):
        self.app=app;self.buttons=[]
        self.page=ttk.LabelFrame(parent,text='上古丹方 / 凶兽入侵',padding=6)
        ttk.Label(self.page,text='自动流程：补齐本重火当前炉阶全部丹方→升炉→出售刚完成炉阶的全部成品。材料不足或冷却中跳过，不买材料、不付费清冷却；下拉框仅用于单次炼制。凶兽入侵复用免费普通主线，仅拾取活动怪奖励，无掉落时停止。',wraplength=850).pack(anchor='w')
        row=ttk.Frame(self.page);row.pack(anchor='w',pady=4)
        choices=['自动选当前炉阶、火候尚未完成且材料足够的配方']
        try:choices += ['%s %s'%(v['id'],v['name']) for v in sorted(table('Stove').values(),key=lambda x:int(x['id']))]
        except (OSError,ValueError,KeyError):pass
        self.recipe=tk.StringVar(value=choices[0])
        ttk.Combobox(row,textvariable=self.recipe,values=choices,state='readonly',width=55).pack(side='left')
        app.ui_settings_fields['上古丹方/配方']=(self.recipe,choices)
        self.password=tk.StringVar(value='')
        password_row=ttk.Frame(self.page);password_row.pack(anchor='w')
        ttk.Label(password_row,text='出售二级密码（有则填，不保存）：').pack(side='left')
        ttk.Entry(password_row,textvariable=self.password,show='*',width=20).pack(side='left')
        for title,action in [('查询炉阶、火候与材料','query'),('一键全炼本重火→升炉→出售本阶成品','batch'),('炼制一次并领取已完成奖励','refine'),('仅领取已完成丹方奖励','claim')]:
            b=ttk.Button(self.page,text=title,command=lambda a=action:self.launch(a));b.pack(anchor='w',pady=2);self.buttons.append(b)
        self.refresh()

    def recipe_id(self):
        value=self.recipe.get().split(' ',1)[0]
        return int(value) if value.isdigit() else 0

    def launch(self,action):
        if self.app.running:return
        try:
            from activity_availability import require_open
            require_open('RUN_ANCIENT_FORMULA')
        except RuntimeError as exc:messagebox.showinfo('上古丹方',str(exc));return
        if not self.app._save_selected_slot():return
        self.app._launch([str(Path(__file__).parent/'ancient_formula.py'),'--action',action,'--recipe',str(self.recipe_id())],extra_env={'ZM5_FORMULA_PASSWORD':self.password.get()})

    def refresh(self):
        from activity_availability import disabled_reason
        if disabled_reason('RUN_ANCIENT_FORMULA'):
            self.page.pack_forget()
        elif not self.page.winfo_manager():
            self.page.pack(fill='x',padx=6,pady=4,before=self.app.activity_task_checks)
