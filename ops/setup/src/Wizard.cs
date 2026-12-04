// The setup window: four short pages. Plain words, big buttons, nothing to type except a name and, only if the share
// refuses this PC, the share account's sign-in. C# 5 syntax only.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace FormPlatform.Setup
{
    public class Wizard : Form
    {
        readonly Ctx c;
        Panel pName, pScan, pRun, pDone;
        TextBox txtName, txtSamples, txtMdb, txtExport, txtUser, txtPass;
        ListView list;
        Label lblRunNote, lblDone, lblCredHelp;
        Panel credBox;
        Button btnInstall, btnBack1, btnCloseRun;
        BackgroundWorker worker;
        bool lastFailed;

        public Wizard(Ctx ctx)
        {
            c = ctx;
            Text = "Form Platform setup " + Util.Version;
            ClientSize = new Size(760, 560);
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            Font = new Font("Segoe UI", 11f);
            BuildNamePage(); BuildScanPage(); BuildRunPage(); BuildDonePage();
            Show(pName);
        }

        void Show(Panel p)
        {
            foreach (Panel x in new Panel[] { pName, pScan, pRun, pDone }) if (x != null) x.Visible = (x == p);
        }

        Panel NewPage()
        {
            Panel p = new Panel(); p.Dock = DockStyle.Fill; p.Padding = new Padding(24);
            Controls.Add(p);
            return p;
        }

        static Label Head(string t, int y) { Label l = new Label(); l.Text = t; l.Font = new Font("Segoe UI Semibold", 16f); l.AutoSize = true; l.Location = new Point(24, y); return l; }
        static Label Body(string t, int y, int h) { Label l = new Label(); l.Text = t; l.Location = new Point(24, y); l.Size = new Size(700, h); return l; }
        static Button Btn(string t, int x, int y, int w) { Button b = new Button(); b.Text = t; b.Location = new Point(x, y); b.Size = new Size(w, 48); b.Font = new Font("Segoe UI Semibold", 11f); return b; }

        // ---- page 1: what is this PC ----
        void BuildNamePage()
        {
            pName = NewPage();
            pName.Controls.Add(Head("What is this PC?", 20));
            pName.Controls.Add(Body("Setup will make this PC a scan station: it copies the scanner's files to the share and starts doing so every time this Windows user signs in. Nothing on the scanner's own folders is changed, moved or deleted.", 70, 70));

            Label l1 = Body("Name for this PC in Admin (an administrator will match it to a terminal):", 160, 28);
            pName.Controls.Add(l1);
            txtName = new TextBox(); txtName.Location = new Point(24, 192); txtName.Size = new Size(420, 30); txtName.Text = string.IsNullOrEmpty(c.TerminalName) ? c.PcName : c.TerminalName;
            pName.Controls.Add(txtName);

            Label l2 = Body("What this PC does:", 240, 28);
            pName.Controls.Add(l2);
            string[] roles = new string[] { "Scan station", "Kiosk (operator screen)  - coming later", "Admin / editor  - coming later", "ERP rack logger  - coming later", "Host  - coming later" };
            for (int i = 0; i < roles.Length; i++)
            {
                CheckBox cb = new CheckBox(); cb.Text = roles[i]; cb.Location = new Point(44, 274 + i * 32); cb.Size = new Size(500, 28);
                cb.Checked = (i == 0); cb.Enabled = false;
                pName.Controls.Add(cb);
            }
            Button next = Btn("Next", 600, 484, 130);
            next.Click += delegate
            {
                if (txtName.Text.Trim().Length == 0) { MessageBox.Show("Please type a name for this PC."); return; }
                c.TerminalName = txtName.Text.Trim(); Show(pScan);
            };
            pName.Controls.Add(next);
            Button undo = Btn("Remove setup from this PC...", 24, 484, 280);
            undo.Click += delegate { OnUndo(); };
            pName.Controls.Add(undo);
        }

        // ---- page 2: scanner software ----
        void BuildScanPage()
        {
            pScan = NewPage();
            pScan.Controls.Add(Head("The scanner software", 20));
            pScan.Controls.Add(Body("These are filled in from the usual place. Change them only if the scanner software is somewhere else on this PC.", 70, 56));
            pScan.Controls.Add(Body("Folder the scanner saves its files in:", 140, 28));
            txtSamples = new TextBox(); txtSamples.Location = new Point(24, 170); txtSamples.Size = new Size(700, 30); txtSamples.Text = c.SamplesDir; pScan.Controls.Add(txtSamples);
            pScan.Controls.Add(Body("The scanner's database file (read only a temporary copy, never the original):", 214, 28));
            txtMdb = new TextBox(); txtMdb.Location = new Point(24, 244); txtMdb.Size = new Size(700, 30); txtMdb.Text = c.DocMdb; pScan.Controls.Add(txtMdb);
            pScan.Controls.Add(Body("Send the measurements to the share as CSV files starting from this date (year-month-day). Leave empty to leave the CSV export off for now:", 288, 56));
            txtExport = new TextBox(); txtExport.Location = new Point(24, 350); txtExport.Size = new Size(200, 30);
            txtExport.Text = string.IsNullOrEmpty(c.ExportStart) ? DateTime.Today.ToString("yyyy-MM-dd") : c.ExportStart;
            pScan.Controls.Add(txtExport);
            Button back = Btn("Back", 24, 484, 130); back.Click += delegate { Show(pName); }; pScan.Controls.Add(back);
            Button next = Btn("Next", 600, 484, 130);
            next.Click += delegate
            {
                string d = txtExport.Text.Trim();
                DateTime dt;
                if (d.Length > 0 && !DateTime.TryParseExact(d, "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out dt))
                { MessageBox.Show("The date must look like 2026-12-03, or be empty."); return; }
                c.SamplesDir = txtSamples.Text.Trim(); c.DocMdb = txtMdb.Text.Trim(); c.ExportStart = d;
                Show(pRun);
            };
            pScan.Controls.Add(next);
        }

        // ---- page 3: run ----
        void BuildRunPage()
        {
            pRun = NewPage();
            pRun.Controls.Add(Head("Check and install", 20));
            lblRunNote = Body("Press Install. Windows may ask you to approve one administrator step: choose Yes.", 66, 52);
            pRun.Controls.Add(lblRunNote);
            list = new ListView(); list.View = View.Details; list.FullRowSelect = true; list.Location = new Point(24, 124); list.Size = new Size(712, 250);
            list.Columns.Add("Step", 210); list.Columns.Add("Result", 90); list.Columns.Add("What happened", 400);
            pRun.Controls.Add(list);

            credBox = new Panel(); credBox.Location = new Point(24, 380); credBox.Size = new Size(712, 96); credBox.Visible = false;
            lblCredHelp = new Label(); lblCredHelp.Text = "The share needs the share account's sign-in. Type it once; Windows keeps it (not setup):"; lblCredHelp.Location = new Point(0, 0); lblCredHelp.Size = new Size(712, 26);
            credBox.Controls.Add(lblCredHelp);
            Label lu = new Label(); lu.Text = "Account:"; lu.Location = new Point(0, 34); lu.Size = new Size(90, 28); credBox.Controls.Add(lu);
            txtUser = new TextBox(); txtUser.Location = new Point(94, 31); txtUser.Size = new Size(250, 30); credBox.Controls.Add(txtUser);
            Label lp = new Label(); lp.Text = "Password:"; lp.Location = new Point(360, 34); lp.Size = new Size(90, 28); credBox.Controls.Add(lp);
            txtPass = new TextBox(); txtPass.Location = new Point(454, 31); txtPass.Size = new Size(250, 30); txtPass.UseSystemPasswordChar = true; credBox.Controls.Add(txtPass);
            pRun.Controls.Add(credBox);

            btnBack1 = Btn("Back", 24, 484, 130); btnBack1.Click += delegate { Show(pScan); }; pRun.Controls.Add(btnBack1);
            btnInstall = Btn("Install", 600, 484, 130); btnInstall.Click += delegate { StartRun(); }; pRun.Controls.Add(btnInstall);
            btnCloseRun = Btn("Close", 450, 484, 130); btnCloseRun.Visible = false; btnCloseRun.Click += delegate { Close(); }; pRun.Controls.Add(btnCloseRun);

            worker = new BackgroundWorker(); worker.WorkerReportsProgress = true;
            worker.DoWork += delegate(object s, DoWorkEventArgs e) { ScanRole.Run(c, delegate(StepResult r) { worker.ReportProgress(0, r); }); };
            worker.ProgressChanged += delegate(object s, ProgressChangedEventArgs e) { AddRow((StepResult)e.UserState); };
            worker.RunWorkerCompleted += delegate { FinishRun(); };
        }

        List<StepResult> results = new List<StepResult>();

        void StartRun()
        {
            list.Items.Clear(); results.Clear(); lastFailed = false;
            if (credBox.Visible && txtUser.Text.Trim().Length > 0 && txtPass.Text.Length > 0)
            { c.ShareUser = txtUser.Text.Trim(); c.SharePassword = txtPass.Text; txtPass.Text = ""; }
            btnInstall.Enabled = false; btnBack1.Enabled = false; credBox.Visible = false;
            lblRunNote.Text = "Working... please wait. This can take a minute.";
            worker.RunWorkerAsync();
        }

        void AddRow(StepResult r)
        {
            results.Add(r);
            ListViewItem it = new ListViewItem(r.Step);
            it.SubItems.Add(r.Level == Level.Ok ? "Done" : r.Level == Level.Warn ? "Note" : "Problem");
            it.SubItems.Add(r.Message + (r.Fix != null ? "  Next: " + r.Fix : ""));
            it.ForeColor = r.Level == Level.Fail ? Color.Firebrick : (r.Level == Level.Warn ? Color.DarkGoldenrod : Color.DarkGreen);
            list.Items.Add(it);
            if (r.Level == Level.Fail) lastFailed = true;
        }

        void FinishRun()
        {
            if (ApplyOutcome()) Show(pDone);
        }

        /// <summary>Updates the run page and the done page after a run. Returns true when nothing failed.</summary>
        bool ApplyOutcome()
        {
            string logWhere = ScanRole.SaveLog(c);
            StepResult last = results.Count > 0 ? results[results.Count - 1] : null;
            if (!lastFailed)
            {
                lblDone.Text = "This PC is set up as a scan station.\r\n\r\nThe copier is running and will start by itself when this Windows user signs in. An administrator can now match \"" + c.TerminalName + "\" to a terminal in Admin.\r\n\r\n" + logWhere;
                return true;
            }
            btnBack1.Enabled = true; btnInstall.Enabled = true; btnInstall.Text = "Try again"; btnCloseRun.Visible = true;
            if (last != null && last.NeedsCredentials)
            {
                lblRunNote.Text = "The share did not accept this PC. Type the share account and password below, then press Try again.";
                credBox.Visible = true;
            }
            else lblRunNote.Text = "Setup stopped at a problem (in red). Fix what it says, then press Try again. " + logWhere;
            return false;
        }

        // ---- screenshots (for the "Try it" CI workflow and for the documentation) ----
        void Snap(Panel p, string dir, string name)
        {
            Show(p);
            Application.DoEvents();
            using (Bitmap bmp = new Bitmap(Width, Height))
            {
                DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                bmp.Save(Path.Combine(dir, name + ".png"), System.Drawing.Imaging.ImageFormat.Png);
            }
        }

        /// <summary>Walks through the pages, runs the steps once and saves a picture of each page plus the transcript. Returns 0 fine, 1 a step failed.</summary>
        public int Snapshot(string dir)
        {
            Directory.CreateDirectory(dir);
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            Location = new Point(10, 10);
            Show();
            Application.DoEvents();
            try
            {
                Snap(pName, dir, "1-what-is-this-pc");
                Snap(pScan, dir, "2-scanner-software");
                results.Clear(); list.Items.Clear(); lastFailed = false;
                ScanRole.Run(c, delegate(StepResult r) { AddRow(r); });
                bool ok = ApplyOutcome();
                Snap(pRun, dir, "3-check-and-install");
                if (ok) { Show(pDone); Snap(pDone, dir, "4-finished"); }
                File.WriteAllText(Path.Combine(dir, "transcript.txt"), c.LogText.ToString());
                return ok ? 0 : 1;
            }
            catch (Exception e)
            {
                File.WriteAllText(Path.Combine(dir, "screenshot-error.txt"), e.ToString());
                File.WriteAllText(Path.Combine(dir, "transcript.txt"), c.LogText.ToString());
                return 1;
            }
            finally { Close(); }
        }

        // ---- page 4: done ----
        void BuildDonePage()
        {
            pDone = NewPage();
            pDone.Controls.Add(Head("Finished", 20));
            lblDone = Body("", 80, 360); pDone.Controls.Add(lblDone);
            Button close = Btn("Close", 600, 484, 130); close.Click += delegate { Close(); }; pDone.Controls.Add(close);
        }

        // ---- undo ----
        void OnUndo()
        {
            if (MessageBox.Show("Stop the scan copier and remove it from this PC?\r\n\r\nIts notes, logs and this PC's name in Admin stay.", "Remove setup", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
            Cursor = Cursors.WaitCursor;
            List<StepResult> rs = ScanRole.Undo(c);
            string where = ScanRole.SaveLog(c);
            Cursor = Cursors.Default;
            string text = "";
            foreach (StepResult r in rs) text += (r.Level == Level.Ok ? "Done: " : "Problem: ") + r.Message + "\r\n";
            MessageBox.Show(text + "\r\n" + where, "Remove setup");
        }
    }
}
