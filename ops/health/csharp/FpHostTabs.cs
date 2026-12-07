// FpHostTabs: the "Set up this host" and "Reset host" tabs (part of MainForm). See FpHostOps.cs for what each action does.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace FpHealth
{
    partial class MainForm
    {
        public TabControl Tabs; ListView lvSetup, lvReset; CheckBox chkBk; List<PlanItem> plan; List<ResetItem> resetItems;

        ListView NewList(params string[] cols)
        {
            var lv = new ListView(); lv.View = View.Details; lv.FullRowSelect = true; lv.GridLines = true; lv.Dock = DockStyle.Fill; lv.HeaderStyle = ColumnHeaderStyle.Nonclickable; lv.Font = fNorm;
            foreach (var c in cols) lv.Columns.Add(c, 100);
            lv.Resize += delegate
            {
                int w = lv.ClientSize.Width;
                lv.Columns[0].Width = (int)(w * 0.30); lv.Columns[1].Width = (int)(w * 0.32); lv.Columns[2].Width = Math.Max(50, w - lv.Columns[0].Width - lv.Columns[1].Width - 4);
            };
            return lv;
        }
        Button NewBtn(string text, EventHandler h) { var b = new Button(); b.Text = text; b.AutoSize = true; b.Margin = new Padding(4); b.Click += h; return b; }
        string AdminNote()
        {
            return Ops.IsAdmin() ? "Running as administrator."
                : "NOT running as administrator. Your own tasks (feed, watchdog) can still be created or removed, but the backup task and some share folders will be refused. For everything, close this window and start FpHealth.exe with right-click > Run as administrator.";
        }

        // ---------------- Set up tab ----------------
        void BuildSetup(TabPage tp)
        {
            var note = new Label(); note.Dock = DockStyle.Top; note.Height = (int)(Font.Size * 5.6); note.Padding = new Padding(4);
            note.Text = "Read-only list of what would change. Nothing happens until you press a numbered button and confirm. " + AdminNote();
            var bar = new FlowLayoutPanel(); bar.Dock = DockStyle.Bottom; bar.Height = (int)(Font.Size * 3.8); bar.FlowDirection = FlowDirection.LeftToRight;
            bar.Controls.Add(NewBtn("Check again", delegate { RefreshSetup(); }));
            bar.Controls.Add(NewBtn("1  Create folders", delegate { RunSetup("folder", "Create the missing folders", Ops.CreateFolders); }));
            bar.Controls.Add(NewBtn("2  Copy app files from repo", delegate { RunSetup("file", "Copy these files from the repo into GoalTracker\\app (old copies are saved first)", Ops.CopyFiles); }));
            bar.Controls.Add(NewBtn("3  Build FpTrackerFeed.exe", delegate { RunSetup("exe", "Build FpTrackerFeed.exe from the repo source with the in-box C# compiler", Ops.BuildExe); }));
            bar.Controls.Add(NewBtn("4  Create or repair tasks", delegate { RunSetup("task", "Open a visible PowerShell window that runs Install-TrackerFeed.ps1 -UseExe (creates or overwrites the feed and watchdog tasks for your account)", Ops.InstallTasks); }));
            lvSetup = NewList("Item", "Now", "What would change");
            tp.Controls.Add(lvSetup); tp.Controls.Add(bar); tp.Controls.Add(note);
        }
        void RefreshSetup()
        {
            Cursor = Cursors.WaitCursor;
            var t = new Thread(delegate ()
            {
                List<PlanItem> p = null; try { p = Ops.Plan(); } catch (Exception) { }
                try { BeginInvoke((Action)delegate { plan = p; FillSetup(); Cursor = Cursors.Default; }); } catch (Exception) { }
            });
            t.IsBackground = true; t.Start();
        }
        void FillSetup()
        {
            lvSetup.Items.Clear(); if (plan == null) return;
            foreach (var p in plan)
            {
                var it = new ListViewItem(new[] { p.Name, p.Now, p.Change == "" ? "nothing" : p.Change });
                it.ForeColor = p.Needs ? Color.FromArgb(0xB0, 0x60, 0x00) : Color.FromArgb(0x2E, 0x7D, 0x32); lvSetup.Items.Add(it);
            }
        }
        void RunSetup(string kind, string what, Action<Action<string>> action)
        {
            if (plan == null) { RefreshSetup(); return; }
            var todo = plan.FindAll(x => x.Kind == kind && x.Needs);
            if (todo.Count == 0) { MessageBox.Show(this, "Nothing to do for this step.", "Set up", MessageBoxButtons.OK, MessageBoxIcon.Information); return; }
            var sb = new StringBuilder(what + ":\r\n\r\n");
            foreach (var p in todo) sb.AppendLine("  " + p.Name + "  (" + p.Now + ")");
            if (MessageBox.Show(this, sb.ToString() + "\r\nProceed?", "Confirm setup step", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) { Log("cancelled: " + what); return; }
            Log("RUN: " + what); Cursor = Cursors.WaitCursor;
            try { action(Log); } catch (Exception ex) { Log("  failed: " + ex.Message); }
            Cursor = Cursors.Default; RefreshSetup();
        }

        // ---------------- Reset tab ----------------
        void BuildReset(TabPage tp)
        {
            var note = new Label(); note.Dock = DockStyle.Top; note.Height = (int)(Font.Size * 9); note.Padding = new Padding(4); note.ForeColor = Color.FromArgb(0x9A, 0x20, 0x20);
            note.Text = "Reset ends and removes OUR host processes and scheduled tasks (the list below) so Setup can start from nothing. It first saves each task as XML in host\\health\\reset-backup\\<time>\\ and can restore them. It never touches data folders (DataForms, GoalTracker data, FPBackups), the ERP connection file, the repo or this program. " + AdminNote();
            chkBk = new CheckBox(); chkBk.Text = "Also include the nightly backup task FormPlatformBackup (normally NOT)"; chkBk.AutoSize = true; chkBk.Dock = DockStyle.Top; chkBk.Padding = new Padding(6, 4, 0, 4);
            chkBk.CheckedChanged += delegate { RefreshReset(); };
            var bar = new FlowLayoutPanel(); bar.Dock = DockStyle.Bottom; bar.Height = (int)(Font.Size * 3.8);
            bar.Controls.Add(NewBtn("Check again", delegate { RefreshReset(); }));
            bar.Controls.Add(NewBtn("Reset host...", delegate { DoReset(); }));
            bar.Controls.Add(NewBtn("Restore tasks from latest backup...", delegate { DoRestore(); }));
            lvReset = NewList("Kind", "Item", "Now");
            tp.Controls.Add(lvReset); tp.Controls.Add(bar); tp.Controls.Add(chkBk); tp.Controls.Add(note);
        }
        void RefreshReset()
        {
            Cursor = Cursors.WaitCursor; bool inc = chkBk.Checked;
            var t = new Thread(delegate ()
            {
                List<ResetItem> l = null; try { l = Ops.ResetItems(inc); } catch (Exception) { }
                try
                {
                    BeginInvoke((Action)delegate
                    {
                        resetItems = l; lvReset.Items.Clear();
                        if (l != null) foreach (var r in l) lvReset.Items.Add(new ListViewItem(new[] { r.Kind == "task" ? "scheduled task" : "process", r.Name + (r.Pid > 0 ? "  (PID " + r.Pid + ")" : ""), r.Note }));
                        Cursor = Cursors.Default;
                    });
                }
                catch (Exception) { }
            });
            t.IsBackground = true; t.Start();
        }
        bool ConfirmTyped(string title, string body, string word)
        {
            using (var f = new Form())
            {
                f.Text = title; f.StartPosition = FormStartPosition.CenterParent; f.ClientSize = new Size(680, 440); f.FormBorderStyle = FormBorderStyle.FixedDialog; f.MaximizeBox = false; f.MinimizeBox = false; f.Font = Font;
                var tb = new TextBox(); tb.Multiline = true; tb.ReadOnly = true; tb.ScrollBars = ScrollBars.Vertical; tb.Dock = DockStyle.Fill; tb.Text = body;
                var bottom = new Panel(); bottom.Dock = DockStyle.Bottom; bottom.Height = 46;
                var lbl = new Label(); lbl.Text = "Type " + word + " to continue:"; lbl.AutoSize = true; lbl.Location = new Point(8, 14);
                var inp = new TextBox(); inp.Location = new Point(250, 10); inp.Width = 120;
                var ok = new Button(); ok.Text = "Go"; ok.Enabled = false; ok.DialogResult = DialogResult.OK; ok.Location = new Point(500, 9);
                var no = new Button(); no.Text = "Cancel"; no.DialogResult = DialogResult.Cancel; no.Location = new Point(585, 9);
                inp.TextChanged += delegate { ok.Enabled = inp.Text == word; };
                bottom.Controls.AddRange(new Control[] { lbl, inp, ok, no });
                f.Controls.Add(tb); f.Controls.Add(bottom); f.CancelButton = no;
                return f.ShowDialog(this) == DialogResult.OK;
            }
        }
        void DoReset()
        {
            bool inc = chkBk.Checked; var items = Ops.ResetItems(inc);
            var sb = new StringBuilder("This will, in this order:\r\n 1. save every task below as XML in host\\health\\reset-backup\\<time>\\ (if any save fails, NOTHING is removed)\r\n 2. end and delete the scheduled tasks\r\n 3. stop the processes\r\n\r\n");
            foreach (var r in items) sb.AppendLine((r.Kind == "task" ? "TASK     " : "PROCESS  ") + r.Name + (r.Pid > 0 ? "  PID " + r.Pid : "") + "   [" + r.Note + "]");
            sb.AppendLine("\r\nNot touched: data folders, FPBackups, ERP connection file, the repo, this program, host\\health." + (inc ? "" : "\r\nThe backup task is NOT included."));
            if (!ConfirmTyped("Reset host", sb.ToString(), "RESET")) { Log("cancelled: reset host"); return; }
            Log("RUN: RESET host (" + items.Count + " items)"); Cursor = Cursors.WaitCursor;
            try { Ops.Reset(inc, Log); } catch (Exception ex) { Log("  failed: " + ex.Message); }
            Cursor = Cursors.Default; RefreshReset(); Refresh();
        }
        void DoRestore()
        {
            string dir = Ops.LatestBackup();
            if (dir == null) { MessageBox.Show(this, "No reset backup found in " + Ops.BackupRoot, "Restore", MessageBoxButtons.OK, MessageBoxIcon.Information); return; }
            var sb = new StringBuilder("Recreate these scheduled tasks from the saved XML in\r\n" + dir + "\r\n\r\n");
            foreach (var e in Ops.BackupEntries(dir)) sb.AppendLine("  schtasks /create /tn " + H.Quote(e[1]) + " /xml " + H.Quote(e[0]) + " /f");
            if (MessageBox.Show(this, sb.ToString() + "\r\nProceed?", "Confirm restore", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) { Log("cancelled: restore tasks"); return; }
            Log("RUN: restore tasks from " + dir);
            try { Ops.Restore(dir, Log); } catch (Exception ex) { Log("  failed: " + ex.Message); }
            RefreshReset(); Refresh();
        }
    }
}
