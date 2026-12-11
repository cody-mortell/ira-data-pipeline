#!/usr/bin/env python3
# send_report.py
# first edit: 02-20-2026
# last edit: 12-10-2026
#
# emails a folder: subject.txt = subject, report.html = body,
# pngs show up inside the email (html uses src='cid:<file name>'), csvs get attached
# sends through msmtp (set up in ~/.msmtprc). who it's from = EMAIL_FROM in config.sh
#
#   python3 send_report.py /home/soilnode/qaqc/email/2026-12-02 me@school.edu
# by hand: run "source config.sh" first, it needs EMAIL_FROM

import email.message
import glob
import os
import subprocess
import sys

folder = sys.argv[1]
to = sys.argv[2]

subject = open(os.path.join(folder, "subject.txt")).read().strip()
html = open(os.path.join(folder, "report.html")).read()

msg = email.message.EmailMessage()
msg["Subject"] = subject
msg["From"] = os.environ["EMAIL_FROM"]
msg["To"] = to
msg.set_content("this email is html, open it in a normal mail app")
msg.add_alternative(html, subtype="html")

# pictures go inside the html part so they show in the body, not as attachments
body = msg.get_payload()[1]
for png in sorted(glob.glob(os.path.join(folder, "*.png"))):
    name = os.path.basename(png)
    if ("cid:" + name) not in html:
        continue
    body.add_related(open(png, "rb").read(), maintype="image", subtype="png",
                     cid="<" + name + ">", filename=name)

for csv in sorted(glob.glob(os.path.join(folder, "*_closures_30d.csv"))):
    msg.add_attachment(open(csv, "rb").read(), maintype="text", subtype="csv",
                       filename=os.path.basename(csv))

# -t = read who it's to from the message
r = subprocess.run(["msmtp", "-t"], input=msg.as_bytes())
if r.returncode != 0:
    sys.exit("msmtp failed")
print("sent: " + subject)
