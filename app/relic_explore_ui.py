"""限时活动专用手动寻宝页，不注册到我的日常模块库。"""
import json
from pathlib import Path
import tkinter as tk
from tkinter import ttk,messagebox
from activity_availability import activity_note,disabled_reason
from relic_explore import nodes,tables
ROOT=Path(__file__).resolve().parent

class RelicExplorePage:
    def __init__(self,app,notebook):
        self.app=app;self.notebook=notebook;self.data=None;self.selected=None;self.buttons=[]
        self.page=ttk.Frame(notebook,padding=10);notebook.add(self.page,text='遗迹寻宝')
        self.summary=tk.StringVar(value='先查询当前存档，显示残页、已探索与可选格子。')
        ttk.Label(self.page,textvariable=self.summary,wraplength=600).pack(anchor='w')
        header=ttk.Frame(self.page);header.pack(fill='x',pady=6)
        self.query_button=ttk.Button(header,text='查询寻宝地图',command=lambda:self.launch('query'))
        self.query_button.pack(side='left');self.buttons.append(self.query_button)
        self.explore_button=ttk.Button(header,text='探索选中普通格（一次）',command=lambda:self.launch('explore'))
        self.explore_button.pack(side='left',padx=(8,0));self.buttons.append(self.explore_button)
        self.special_button=ttk.Button(header,text='探宝一次精英/噩梦关（尚未实测）',command=lambda:self.launch('special'))
        self.special_button.pack(side='left',padx=(8,0));self.buttons.append(self.special_button)
        self.deadline=tk.StringVar();ttk.Label(self.page,textvariable=self.deadline).pack(anchor='w',pady=4)
        ttk.Label(self.page,text='普通格每次消耗8残页；展示的是配置奖励池，实际随机下发。精英/噩梦格开局后等10秒提交成功结算，服务器接受情况尚待实测。\n本页只手动寻宝，不加入“我的日常”；四项日常任务领奖仍在活动副本中。',wraplength=1000).pack(anchor='w',pady=4)
        area=ttk.Frame(self.page);area.pack(fill='both',expand=True)
        area.rowconfigure(0,weight=1);area.columnconfigure(0,weight=1)
        self.canvas=tk.Canvas(area,height=340,highlightthickness=0,background='#f4f6f8')
        self.canvas.grid(row=0,column=0,sticky='nsew')
        xs=ttk.Scrollbar(area,orient='horizontal',command=self.canvas.xview);xs.grid(row=1,column=0,sticky='ew')
        ys=ttk.Scrollbar(area,orient='vertical',command=self.canvas.yview);ys.grid(row=0,column=1,sticky='ns')
        self.canvas.configure(xscrollcommand=xs.set,yscrollcommand=ys.set)
        self.detail=tk.Text(self.page,height=7,wrap='word',state='disabled')
        self.detail.pack(fill='x',pady=(8,4))
        for button in self.buttons:button._activity_key='RUN_RELIC_TREASURE'
        try:self.rows=nodes(tables(),{})
        except Exception:self.rows=[]
        self.draw();self.tick()

    def positions(self):
        byid={r['id']:r for r in self.rows};positions={};lane=[0]
        def place(mid,col,row):
            if mid in positions or mid not in byid:return
            positions[mid]=(col*185+15,row*145+20)
            for i,key in enumerate(byid[mid]['next'].split(';')):
                if key=='-1':continue
                childrow=row
                if i:lane[0]+=1;childrow=lane[0]
                place(int(key),col+1,childrow)
        for row in self.rows:
            if row['prev']==0:place(row['id'],0,0)
        return positions

    def draw(self):
        c=self.canvas;c.delete('all');pos=self.positions()
        for row in self.rows:
            if row['id'] not in pos:continue
            x,y=pos[row['id']]
            for key in row['next'].split(';'):
                if key!='-1' and int(key) in pos:
                    nx,ny=pos[int(key)];c.create_line(x+165,y+56,nx,ny+56,arrow='last',fill='#7c8b99',width=2)
        for row in self.rows:
            if row['id'] not in pos:continue
            x,y=pos[row['id']];tag='node'+str(row['id'])
            color='#e5e9ed' if not self.data or not row['unlocked'] else '#ddf4e3' if row['status']=='已探索' else '#fff0c7'
            c.create_rectangle(x,y,x+165,y+113,fill=color,outline='#2868b2' if self.selected==row['id'] else '#a7b3bd',width=3 if self.selected==row['id'] else 1,tags=tag)
            status=row['status'] if self.data else '待查询'
            reward='、'.join(row['rewards'][:3])+('等' if len(row['rewards'])>3 else '')
            c.create_text(x+82,y+12,text='%s · %s'%(row['id'],row['name']),anchor='n',width=153,tags=tag)
            c.create_text(x+82,y+38,text='%s｜%s残页'%(status,row['cost']),anchor='n',width=153,tags=tag)
            c.create_text(x+82,y+61,text='可能奖励：'+reward,anchor='n',width=153,tags=tag)
            c.tag_bind(tag,'<Button-1>',lambda event,mid=row['id']:self.select(mid))
        c.configure(scrollregion=c.bbox('all') or (0,0,1,1))

    def select(self,mid):
        self.selected=mid;self.draw()
        row=next(r for r in self.rows if r['id']==mid)
        text='%s｜%s｜消耗%s张藏宝图残页\n后续格子：%s\n可能事件：%s\n可能奖励：%s\n%s'%(row['name'],row['status'] if self.data else '请先查询存档',row['cost'],row['next'].replace(';','、'),'、'.join(row['events']),'、'.join(row['rewards']),
            '普通事件，确认后仅探索一次。' if row['ordinary'] else '特殊格：进关后等待10秒提交成功结算；是否成功以服务器返回为准。')
        self.detail.configure(state='normal');self.detail.delete('1.0','end');self.detail.insert('1.0',text);self.detail.configure(state='disabled')

    def render(self,data):
        self.data=data;self.rows=data['nodes']
        self.summary.set('槽%s｜残页%s张｜当前位置%s'%(data['slot'],data['pages'],data['curId']))
        self.draw()
        if self.selected is not None and any(r['id']==self.selected for r in self.rows):self.select(self.selected)

    def tick(self):
        reason=disabled_reason('RUN_RELIC_TREASURE');self.deadline.set(activity_note('RUN_RELIC_TREASURE'))
        hidden='hidden' in self.notebook.tab(self.page,'state')
        if reason and not hidden:self.notebook.hide(self.page)
        elif not reason and hidden:self.notebook.add(self.page,text='遗迹寻宝')
        busy=self.app.running or bool(reason)
        self.query_button.configure(state='disabled' if busy else 'normal')
        node=next((r for r in self.rows if r['id']==self.selected),None)
        ready=self.data and node and node['unlocked'] and not node['limited'] and self.data['pages']>=node['cost']
        self.explore_button.configure(state='normal' if ready and node['ordinary'] and not busy else 'disabled')
        self.special_button.configure(state='normal' if ready and not node['ordinary'] and not busy else 'disabled')
        self.page.after(500,self.tick)

    def launch(self,action):
        if self.app.running or not self.app._save_selected_slot():return
        try:
            args=[str(ROOT/'relic_explore.py'),'--action','explore' if action=='special' else action]
            if action in ('explore','special'):
                a=json.loads((ROOT/'account.local.json').read_text(encoding='utf-8-sig'));d=self.data
                if not d or str(a['username'])!=d['account'] or int(a['record_index'])!=d['slot']:raise ValueError('请重新查询当前账号及槽位')
                node=next(r for r in self.rows if r['id']==self.selected)
                if (action=='special') == node['ordinary']:raise ValueError('请使用所选格子对应的普通或精英/噩梦按钮')
                if not node['unlocked'] or node['limited'] or d['pages']<node['cost']:raise ValueError('格子未解锁、次数已用完或残页不足')
                timing='普通事件按回包结算。' if node['ordinary'] else '进关后等待10秒，提交成功结算；特殊格尚未联机验证。'
                if not messagebox.askyesno('确认寻宝','探索%s一次，消耗%s张残页。\n%s\n确认？'%(node['name'],node['cost'],timing),parent=self.page):return
                args+=['--account',d['account'],'--slot',str(d['slot']),'--act-id',str(d['actId']),'--id',str(node['id'])]
            self.data=None;self.app._launch(args)
        except (ValueError,KeyError,StopIteration) as exc:messagebox.showerror('未执行',str(exc),parent=self.page)
