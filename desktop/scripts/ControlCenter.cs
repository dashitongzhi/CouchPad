// Compiled with the in-box .NET Framework C# 5 compiler.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Net.NetworkInformation;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static partial class Tray
{
    static readonly string AndroidMarker = Path.Combine(Folder, "android-usb.enabled");
    static readonly string AddressFile = Path.Combine(Folder, "lan-address.txt");
    static volatile int sessionCount, legacyCount;
    static volatile string lastClient = "";
    static Center center;

    static void UpdateSessions(string line)
    {
        var count = Regex.Match(line, @"\bactive_sessions=(\d+)");
        int n;
        if (!count.Success || !Int32.TryParse(count.Groups[1].Value, out n)) return;
        sessionCount = n;
        var legacy = Regex.Match(line, @"\blegacy_sessions=(\d+)");
        int old;
        legacyCount = legacy.Success && Int32.TryParse(legacy.Groups[1].Value, out old) ? old : 0;
        var client = Regex.Match(line, "client=\\\"?(iPhone|Android)");
        if (client.Success) lastClient = client.Groups[1].Value;
    }

    static void ApplyAddress(ProcessStartInfo info)
    {
        if (!File.Exists(AddressFile)) return;
        string value = File.ReadAllText(AddressFile).Trim();
        if (value == "") info.EnvironmentVariables.Remove("LAZYDECK_LAN_IP");
        else info.EnvironmentVariables["LAZYDECK_LAN_IP"] = value;
    }

    static void ShowCenter()
    {
        if (center == null || center.IsDisposed) center = new Center();
        if (center.WindowState == FormWindowState.Minimized) center.WindowState = FormWindowState.Normal;
        center.Show();
        center.Activate();
    }

    // Only display data returned by --control-info. No token or shell commands.
    public class Options {
        public string name { get; set; }
        public int lan_port { get; set; }
        public int usb_mobile_port { get; set; }
        public bool enable_mdns { get; set; }
        public bool enable_usbmux { get; set; }
    }
    public class Touch {
        public decimal default_sensitivity { get; set; }
        public bool natural_scroll { get; set; }
    }
    public class Item {
        public string label { get; set; }
        public string detail { get; set; }
    }
    public class Group {
        public string name { get; set; }
        public Item[] items { get; set; }
    }
    public class Summary {
        public Options server { get; set; }
        public Touch touchpad { get; set; }
        public Group[] groups { get; set; }
        public string host { get; set; }
        public string name { get; set; }
    }

    static Summary ReadSummary()
    {
        int code;
        var json = RunDaemonHelper("--control-info", out code);
        if (code != 0) throw new InvalidDataException("无法读取设置，请检查 config.yaml。");
        return new JavaScriptSerializer().Deserialize<Summary>(json);
    }

    sealed class Center : Form
    {
        static readonly Color Ink = Color.FromArgb(27,37,53), Muted = Color.FromArgb(86,101,122),
            Accent = Color.FromArgb(23,91,205), Pale = Color.FromArgb(228,238,255);
        readonly Panel[] pages = new Panel[3];
        readonly Button[] tabs = new Button[3];
        readonly Timer clock = new Timer { Interval = 1000 };
        readonly PictureBox qr = new PictureBox { BackColor = Color.White, SizeMode = PictureBoxSizeMode.Zoom };
        readonly TextBox machine = new TextBox { MaxLength = 60 };
        readonly ComboBox network = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        readonly NumericUpDown lan = Port(), usb = Port();
        readonly TrackBar speed = new TrackBar { Minimum=10, Maximum=60, TickStyle=TickStyle.None, AutoSize=false };
        readonly ListView shortcuts = new ListView { View=View.Details, FullRowSelect=true, BorderStyle=BorderStyle.None };
        readonly TextBox logs = new TextBox { Multiline=true, ReadOnly=true, WordWrap=false, ScrollBars=ScrollBars.Both,
            BackColor=Color.FromArgb(25,34,49), ForeColor=Color.FromArgb(217,232,252), BorderStyle=BorderStyle.None };
        CheckBox login, ble, natural, mdns, mux, adb;
        Label status, address, computer, cable, connections, scale, note, saved, qrLabel;
        Button service, restart, save;
        Summary snapshot;
        string baseline, chosenAddress;
        bool loading, refreshing;
        long logSize = -1;
        int selected;
        public Center()
        {
            Text="LazyDeck 控制中心";
            Icon=appIcon;
            Font=new Font("Microsoft YaHei UI",9F);
            ForeColor=Ink;
            BackColor=Color.FromArgb(245,247,251);
            AutoScaleDimensions=new SizeF(96,96);
            AutoScaleMode=AutoScaleMode.Dpi;
            StartPosition=FormStartPosition.CenterScreen;
            FormBorderStyle=FormBorderStyle.FixedSingle;
            MaximizeBox=false;
            ClientSize=new Size(902,612);
            AutoScroll=true;
            var side=Place(this,new Panel {BackColor=Color.White},0,0,188,612);
            Place(side,new PictureBox {Image=appIcon.ToBitmap(),SizeMode=PictureBoxSizeMode.Zoom},18,26,34,34);
            LabelAt(side,"LazyDeck",61,23,125,34,15,true);
            status=LabelAt(side,"",20,68,162,30,9,false);
            string[] titles={"连接与配对","触控与服务","快捷键与日志"};
            for(int i=0;i<3;i++){
                int index=i;
                tabs[i]=Btn(side,titles[i],12,124+i*50,164,40,delegate{SelectPage(index);});
                tabs[i].TextAlign=ContentAlignment.MiddleLeft;
                tabs[i].Padding=new Padding(12,0,0,0);
                tabs[i].FlatAppearance.BorderSize=0;
                var page=pages[i]=Place(this,new Panel(),188,0,714,568);
                LabelAt(page,titles[i],26,18,360,42,17,true);
            }
            service=Btn(side,"停止服务",14,510,160,36,delegate{if(Running)Stop();else Start();Tick();});
            restart=Btn(side,"重启服务",14,554,160,34,delegate{Restart();Tick();});
            note=LabelAt(this,"",214,570,662,32,9,false);
            BuildOverview(); BuildSettings(); BuildActivity();
            SelectPage(0);
            clock.Tick+=delegate{Tick();};
            Shown+=delegate{
                var area=Screen.FromControl(this).WorkingArea;
                if(Width>area.Width||Height>area.Height){
                    Size=new Size(Math.Min(Width,area.Width),Math.Min(Height,area.Height));
                    CenterToScreen();
                }
                Tick();clock.Start();RefreshData(true);
            };
            FormClosing+=delegate(object sender,FormClosingEventArgs args){
                if(args.CloseReason==CloseReason.UserClosing && Dirty() &&
                    MessageBox.Show(this,"放弃尚未保存的设置？",Text,MessageBoxButtons.YesNo)!=DialogResult.Yes)args.Cancel=true;
            };
            FormClosed+=delegate{clock.Dispose(); if(qr.Image!=null)qr.Image.Dispose();};
        }

        static T Place<T>(Control parent,T child,int x,int y,int w,int h) where T:Control
        {
            child.SetBounds(x,y,w,h);parent.Controls.Add(child);return child;
        }
        static Label LabelAt(Control parent,string text,int x,int y,int w,int h,float size,bool bold)
        {
            return Place(parent,new Label { Text=text,AutoEllipsis=true,TextAlign=ContentAlignment.MiddleLeft,
                ForeColor=bold?Ink:Muted,Font=new Font("Microsoft YaHei UI",size,bold?FontStyle.Bold:FontStyle.Regular)},x,y,w,h);
        }
        static Panel Card(Control page,int x,int y,int w,int h)
        {
            return Place(page,new Panel {BackColor=Color.White},x,y,w,h);
        }
        static Button Btn(Control parent,string text,int x,int y,int w,int h,Action action)
        {
            var b=Place(parent,new Button {Text=text,FlatStyle=FlatStyle.Flat,BackColor=Color.White,
                ForeColor=Accent,Cursor=Cursors.Hand},x,y,w,h);
            b.FlatAppearance.BorderColor=Color.FromArgb(214,223,236);
            b.Click+=delegate{Attempt(action);};return b;
        }
        static CheckBox Check(Control parent,string text,int x,int y,int w)
        {
            return Place(parent,new CheckBox{Text=text,AutoSize=false},x,y,w,30);
        }
        static NumericUpDown Port(){return new NumericUpDown{Minimum=1,Maximum=65535};}
        void SelectPage(int index)
        {
            selected=index;
            for(int i=0;i<3;i++){
                pages[i].Visible=i==index;
                tabs[i].BackColor=i==index?Pale:Color.White;
                tabs[i].ForeColor=i==index?Accent:Muted;
            }
        }
        void BuildOverview()
        {
            var page=pages[0];
            Btn(page,"刷新",598,24,88,30,delegate{RefreshData(false);});
            var left=Card(page,26,76,324,316);
            LabelAt(left,"这台电脑",20,12,270,32,11,true);
            computer=LabelAt(left,"读取中…",20,50,285,32,13,true);
            connections=LabelAt(left,"",20,84,286,26,9,false);
            LabelAt(left,"局域网地址",20,128,270,22,9,false);
            address=LabelAt(left,"",20,150,288,32,12,true);
            Btn(left,"复制地址",20,191,102,32,delegate{
                if(address.Text.Length>0){Clipboard.SetText(address.Text);note.Text="已复制局域网地址";}
            });
            Btn(left,"放大二维码",132,191,117,32,ShowPairing);
            cable=LabelAt(left,"",20,251,282,35,9,false);
            var right=Card(page,364,76,322,316);
            LabelAt(right,"手机扫码配对",19,12,275,30,11,true);
            Place(right,qr,42,44,238,238);
            qrLabel=LabelAt(right,"正在生成二维码…",12,282,298,25,9,false);
            qrLabel.TextAlign=ContentAlignment.MiddleCenter;
            var card=Card(page,26,406,660,150);
            login=Check(card,"登录 Windows 时自动启动",20,13,320);
            ble=Check(card,"蓝牙备用通道 (BLE)",360,13,278);
            LabelAt(card,"修改蓝牙选项后会重启正在运行的服务。",20,45,606,27,9,false);
            LabelAt(card,"连接排查",20,93,101,30,10,true);
            Btn(card,"防火墙设置",135,92,130,32,delegate{Process.Start("control.exe","firewall.cpl");});
            Btn(card,"打开配置目录",277,92,132,32,OpenFolder);
            Btn(card,"查看日志",421,92,110,32,delegate{SelectPage(2);Tick();});
            login.Click+=delegate{Attempt(ToggleLogin);Tick();};
            ble.Click+=delegate{Attempt(ToggleBluetooth);Tick();};
        }
        void BuildSettings()
        {
            var page=pages[1];
            var touch=Card(page,26,76,660,147);
            LabelAt(touch,"指针灵敏度",20,10,160,32,11,true);
            scale=LabelAt(touch,"",470,10,80,30,11,true);
            Btn(touch,"默认",555,11,84,29,delegate{speed.Value=28;});
            LabelAt(touch,"0.5×",20,48,48,28,9,false);
            Place(touch,speed,75,47,509,35);
            LabelAt(touch,"3.0×",596,48,52,28,9,false);
            natural=Check(touch,"自然滚动方向",20,94,230);
            var server=Card(page,26,237,660,250);
            LabelAt(server,"电脑显示名称",20,12,280,29,9,false);
            Place(server,machine,20,43,290,29);
            LabelAt(server,"广播地址",336,12,280,29,9,false);
            Place(server,network,336,43,302,29);
            LabelAt(server,"局域网端口",20,84,280,25,9,false);
            LabelAt(server,"USB 端口",336,84,280,25,9,false);
            Place(server,lan,20,114,290,29); Place(server,usb,336,114,302,29);
            mdns=Check(server,"局域网发现 (Bonjour / mDNS)",20,158,306);
            mux=Check(server,"iPhone USB 直连 (usbmux)",336,158,300);
            adb=Check(server,"Android USB 自动连接（需已授权的 adb）",20,200,610);
            saved=LabelAt(page,"",27,505,355,42,9,false);
            Btn(page,"还原",400,507,105,38,delegate{RefreshData(true);});
            save=Btn(page,"保存并应用",517,507,169,38,SaveSettings);
            save.BackColor=Accent; save.ForeColor=Color.White;
            speed.ValueChanged+=delegate{Changed();};
            foreach(var check in new[]{natural,mdns,mux,adb})check.CheckedChanged+=delegate{Changed();};
            machine.TextChanged+=delegate{Changed();};
            network.SelectedIndexChanged+=delegate{Changed();};
            lan.ValueChanged+=delegate{Changed();}; usb.ValueChanged+=delegate{Changed();};
            save.Enabled=false;
        }
        static void OpenFolder(){Process.Start("explorer.exe","\""+Folder+"\"");}
        void BuildActivity()
        {
            var page=pages[2];
            Btn(page,"编辑 config.yaml",397,24,154,32,OpenConfigFile);
            Btn(page,"打开目录",563,24,123,32,OpenFolder);
            var card=Card(page,26,76,660,238);
            Place(card,shortcuts,14,9,632,220);
            shortcuts.Columns.Add("快捷键",250);
            shortcuts.Columns.Add("动作",345);
            LabelAt(page,"实时日志",26,322,180,40,11,true);
            Btn(page,"复制日志",431,327,118,30,delegate{
                if(logs.TextLength>0){Clipboard.SetText(logs.Text);note.Text="已复制当前日志";}
            });
            Btn(page,"打开日志文件",561,327,125,30,OpenLogFile);
            var box=Place(page,new Panel{BackColor=logs.BackColor},26,368,660,190);
            Place(box,logs,12,10,636,169);
        }

        void Tick()
        {
            bool alive=Running;
            int count=alive?sessionCount:0;
            status.Text=!alive?"●  服务已停止":count>0?"●  已连接":"●  等待连接";
            status.ForeColor=alive?Color.FromArgb(13,126,90):Muted;
            connections.Text=count>0 ? (legacyCount>0 ? "含旧版未加密连接，建议更新手机端" :
                lastClient+"  ·  "+count+" 条连接  ·  v2 已加密") : alive?"等待手机连接":"服务已停止";
            service.Text=alive?"停止服务":"启动服务"; restart.Enabled=alive;
            ble.Checked=File.Exists(Marker);
            try {login.Checked=Enabled();}catch{login.Enabled=false;}
            if(!refreshing && snapshot!=null && File.Exists(ConfigFile) && File.GetLastWriteTimeUtc(ConfigFile)!=lastChange){
                if(Dirty()) note.Text="配置文件已在外部更改，请还原后再编辑。";
                else RefreshData(true);
            }
            if(selected!=2||!File.Exists(LogFile))return;
            try{
                using(var file=new FileStream(LogFile,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)){
                    if(file.Length==logSize)return;
                    logSize=file.Length;
                    file.Position=Math.Max(0,logSize-32768);
                    using(var reader=new StreamReader(file,Encoding.UTF8)){
                        if(file.Position>0) reader.ReadLine();
                        logs.Text=reader.ReadToEnd();
                    }
                }
                logs.SelectionStart=logs.TextLength;
                logs.ScrollToCaret();
            }catch(IOException){logSize=-1;}
        }

        DateTime lastChange;
        string NetworkChoice {get{return network.SelectedIndex<=0?"":network.Text;}}
        bool ServerChanged()
        {
            var o=snapshot.server;
            return machine.Text.Trim()!=o.name || lan.Value!=o.lan_port || usb.Value!=o.usb_mobile_port
                || mdns.Checked!=o.enable_mdns || mux.Checked!=o.enable_usbmux || adb.Checked!=File.Exists(AndroidMarker)
                || NetworkChoice!=chosenAddress;
        }
        bool Dirty()
        {
            return !loading && snapshot!=null && (ServerChanged() || speed.Value!=initialSpeed
                || natural.Checked!=snapshot.touchpad.natural_scroll);
        }
        int initialSpeed;
        void Changed()
        {
            if(loading)return;
            bool dirty=Dirty();
            scale.Text=(speed.Value/20M).ToString("0.00")+"×";
            saved.Text=dirty?(ServerChanged()?"应用后将重启正在运行的服务":"触控设置将自动同步到手机"):"设置已同步";
            tabs[1].Text=dirty?"触控与服务   •":"触控与服务";
            save.Enabled=dirty&&!refreshing;
        }

        void LoadSettings(Summary data,string raw)
        {
            loading=true;
            try{
                snapshot=data; baseline=raw;
                machine.Text=data.server.name;
                lan.Value=data.server.lan_port; usb.Value=data.server.usb_mobile_port;
                mdns.Checked=data.server.enable_mdns; mux.Checked=data.server.enable_usbmux;
                adb.Checked=File.Exists(AndroidMarker);
                natural.Checked=data.touchpad.natural_scroll;
                speed.Value=initialSpeed=(int)Math.Max(10M,Math.Min(60M,Math.Round(data.touchpad.default_sensitivity*20)));
                chosenAddress=File.Exists(AddressFile)?File.ReadAllText(AddressFile).Trim():
                    (Environment.GetEnvironmentVariable("LAZYDECK_LAN_IP")??"");
                network.Items.Clear();network.Items.Add("自动选择");
                foreach(var adapter in NetworkInterface.GetAllNetworkInterfaces()){
                    if(adapter.OperationalStatus!=OperationalStatus.Up)continue;
                    foreach(var entry in adapter.GetIPProperties().UnicastAddresses){
                        var ip=entry.Address;
                        if(ip.AddressFamily!=System.Net.Sockets.AddressFamily.InterNetwork)continue;
                        var b=ip.GetAddressBytes();
                        if(b[0]==10||(b[0]==172 && b[1]>=16 && b[1]<32)||(b[0]==192 && b[1]==168)){
                            if(!network.Items.Contains(ip.ToString()))network.Items.Add(ip.ToString());
                        }
                    }
                }
                if(chosenAddress!=""&&!network.Items.Contains(chosenAddress))network.Items.Add(chosenAddress);
                network.SelectedIndex=chosenAddress==""?0:network.Items.IndexOf(chosenAddress);
            }finally{loading=false;Changed();}
        }

        async void RefreshData(bool discard)
        {
            if(refreshing)return;
            refreshing=true; save.Enabled=false;
            Bitmap bitmap=null;
            try{
                note.Text="正在读取配置…";
                string raw=File.ReadAllText(ConfigFile);
                var stamp=File.GetLastWriteTimeUtc(ConfigFile);
                Summary data=await Task.Run(()=>ReadSummary());
                if(IsDisposed)return;
                if(discard||!Dirty()) LoadSettings(data,raw);
                lastChange=stamp;
                computer.Text=data.name;
                address.Text=data.host+":"+data.server.lan_port;
                cable.Text="USB   127.0.0.1:"+data.server.usb_mobile_port;
                shortcuts.BeginUpdate();
                shortcuts.Items.Clear();shortcuts.Groups.Clear();
                foreach(var group in data.groups){
                    var category=new ListViewGroup(group.name+"   ·   "+group.items.Length+" 项");
                    shortcuts.Groups.Add(category);
                    foreach(var item in group.items)shortcuts.Items.Add(new ListViewItem(new[]{item.label,item.detail},category));
                }
                shortcuts.EndUpdate();
                note.Text="编辑快捷键并保存 config.yaml 后，手机会自动同步。";
                qrLabel.Text="正在生成二维码…";
                bitmap=await Task.Run(delegate{string h,a;return BuildPairingBitmap(out h,out a);});
                if(IsDisposed){bitmap.Dispose();return;}
                var previous=qr.Image;qr.Image=bitmap;
                if(previous!=null)previous.Dispose();
                qrLabel.Text="已配对的手机可直接连接";
            }catch(Exception){
                if(!IsDisposed){
                    lastChange=File.GetLastWriteTimeUtc(ConfigFile);
                    note.Text="配置或二维码读取失败，请检查 config.yaml 后刷新。";
                    qrLabel.Text="暂不可用";
                    if(qr.Image!=null){qr.Image.Dispose();qr.Image=null;}
                }
            }finally{refreshing=false;if(!IsDisposed)Changed();}
        }

        // Patch only existing simple scalar lines. Preserve all other YAML,
        // including comments, credentials and custom shortcut definitions.
        static string SetScalar(string raw,string section,string key,string value)
        {
            var lines=raw.Split('\n');
            bool inside=false;
            for(int i=0;i<lines.Length;i++){
                string line=lines[i].TrimEnd('\r');
                if(Regex.IsMatch(line,@"^[^\s#]"))inside=Regex.IsMatch(line,"^"+section+@":\s*(#.*)?$");
                if(!inside)continue;
                var match=Regex.Match(line,@"^(  "+key+@":\s*)(.*)$");
                if(!match.Success)continue;
                string tail=match.Groups[2].Value;
                var comment=Regex.Match(tail,@"\s+#.*$");
                if(key=="name" && comment.Success && (tail.Substring(comment.Index).Contains("\"")||tail.Substring(comment.Index).Contains("'")))
                    throw new InvalidDataException("名称格式较复杂，请在 config.yaml 中编辑。");
                lines[i]=match.Groups[1].Value+value+comment.Value+(lines[i].EndsWith("\r")?"\r":"");
                return String.Join("\n",lines);
            }
            throw new InvalidDataException("找不到标准配置项 "+section+"."+key+"，请编辑 config.yaml。");
        }
        void SaveSettings()
        {
            if(!Dirty()||refreshing)return;
            if(lan.Value<1024||usb.Value<1024||lan.Value==usb.Value)
                throw new InvalidDataException("端口范围为 1024–65535，两个端口必须不同。");
            var o=snapshot.server;
            var t=snapshot.touchpad;
            string raw=baseline;
            var ci=CultureInfo.InvariantCulture;
            if(machine.Text.Trim()!=o.name)raw=SetScalar(raw,"server","name",new JavaScriptSerializer().Serialize(machine.Text.Trim()));
            if(lan.Value!=o.lan_port)raw=SetScalar(raw,"server","lan_port",lan.Value.ToString(ci));
            if(usb.Value!=o.usb_mobile_port)raw=SetScalar(raw,"server","usb_mobile_port",usb.Value.ToString(ci));
            if(mdns.Checked!=o.enable_mdns)raw=SetScalar(raw,"server","enable_mdns",mdns.Checked?"true":"false");
            if(mux.Checked!=o.enable_usbmux)raw=SetScalar(raw,"server","enable_usbmux",mux.Checked?"true":"false");
            if(speed.Value!=initialSpeed)raw=SetScalar(raw,"touchpad","default_sensitivity",(speed.Value/20M).ToString(ci));
            if(natural.Checked!=t.natural_scroll)raw=SetScalar(raw,"touchpad","natural_scroll",natural.Checked?"true":"false");
            bool restartNeeded=ServerChanged() && Running;
            string temp=Path.Combine(Folder,".settings-"+Guid.NewGuid().ToString("N")+".tmp");
            try{
                File.WriteAllText(temp,raw,new UTF8Encoding(false));
                var validation=new ProcessStartInfo(DaemonPath,"--validate --config \""+temp+"\""){
                    UseShellExecute=false,CreateNoWindow=true,RedirectStandardError=true,RedirectStandardOutput=true};
                using(var proc=Process.Start(validation)){
                    proc.BeginErrorReadLine();proc.BeginOutputReadLine();
                    if(!proc.WaitForExit(5000)){proc.Kill();throw new TimeoutException("校验超时，未保存。");}
                    if(proc.ExitCode!=0)throw new InvalidDataException("配置校验失败，未保存。");
                }
                if(File.ReadAllText(ConfigFile)!=baseline)throw new IOException("配置文件已改变，请先还原以载入最新设置。");
                if(raw!=baseline)File.Replace(temp,ConfigFile,null);
                if(NetworkChoice!=chosenAddress)File.WriteAllText(AddressFile,NetworkChoice);
                if(adb.Checked)File.WriteAllText(AndroidMarker,"");else File.Delete(AndroidMarker);
            }finally{if(File.Exists(temp))File.Delete(temp);}
            if(restartNeeded)Restart();
            RefreshData(true);
        }
    }
}
