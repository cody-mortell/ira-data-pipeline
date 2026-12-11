# Setup

first edit: 02-12-2026, last edit: 12-10-2026

Do soilnode first, then each MX. `de` is the site in all the examples.

## 1. rclone (soilnode + each MX)

```
sudo apt install rclone
rclone config
```

New remote, name it `gdrive_lab`, type `drive`, scope 1, say no to auto config, and yes to shared drive. It gives you a command to run on a computer with a browser, paste the result back in.

```
rclone lsd gdrive_lab:
```

Should see: the folders on the drive.

Make these folders on the drive if they aren't there. The names go in config.sh.

```
raw-data/chamber/de
raw-data/chamber/raw_csv
logs/status
logs/soilnode
```

## 2. Old files (laptop, skip if there aren't any)

```
python3 tools/usf_to_gz.py de <folder with USF files> <out folder>
```

Should see: `written` for each file. `duplicate` is a copy. Look at any `conflict` by hand.

Put the .gz files in raw-data/chamber/de and de_manifest.csv in raw-data/chamber.

## 3. Soilnode

On soilnode:

```
mkdir -p ~/qaqc/scripts
```

From the laptop, in this repo:

```
scp soilnode/*.* soilnode/systemd/* soilnode@<address>:~/qaqc/scripts/
```

Back on soilnode, fill in config.sh:

```
cd ~/qaqc/scripts
chmod +x *.sh
cp config.example.sh config.sh
nano config.sh
```

Run it once. The first time takes a while.

```
./pull_new.sh
tail -20 ~/qaqc/logs/soilnode_$(date +%F).log
```

Should see: `pull_new done`, no ERROR.

Set up msmtp (~/.msmtprc) with the account that sends the email, then:

```
./daily_email.sh
```

Should see: the email.

Turn on the timers:

```
sudo cp *.service *.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now pull-new.timer qaqc-email.timer qaqc-restarts.timer
systemctl list-timers
```

Should see: all 3 in the list.

## 4. MX

In the eosMX software, set maxlength to 12 hours.

Copy everything in mx/ and mx/systemd/ to ~/scripts on the MX, then fill in config.sh:

```
cd ~/scripts
chmod +x *.sh
cp config.example.sh config.sh
nano config.sh
```

Run it once:

```
./mx_to_gdrive.sh
tail ~/mx_upload/logs/mx_to_gdrive_$(date +%F).log
```

Should see: `uploaded` for each file, then `snapshot uploaded`.

It only looks at the last 3 days. To go back further, make DAYS bigger in config.sh for one run.

Check the N2O analyzer is connected:

```
ss -tn | grep 1883
```

Should see: one line with ESTAB.

Turn on the timers. The first line puts your username in the service files.

```
sed -i "s/USERNAME/$(whoami)/" *.service
sudo cp *.service *.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now mx-to-gdrive.timer mx-li7820-watch.timer
sudo systemctl enable mx-boot-alert.timer
systemctl list-timers
```

Should see: mx-to-gdrive and mx-li7820-watch. mx-boot-alert starts at the next boot.

## If something's wrong

Logs are in ~/qaqc/logs on soilnode and ~/mx_upload/logs on the MX.

To remake the combined csv by hand:

```
~/qaqc/scripts/build_all.sh de
```

To leave a file out of the combined csv, change its status in the manifest on the drive, then run that.
