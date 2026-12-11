# settings for the soilnode scripts
# copy this to config.sh and change it. config.sh stays off github
# first edit: 02-20-2026
# last edit: 12-10-2026

BASE="/home/soilnode/qaqc"
SITES="de nc"

# drive folders. gdrive_lab = the rclone remote, spaces are fine
RAW="gdrive_lab:my project/raw-data/chamber"
ALL_CSV="$RAW/raw_csv"
STATUS="gdrive_lab:my pipeline/logs/status"
LOGS_DRIVE="gdrive_lab:my pipeline/logs/soilnode"

# combined csv, de_v3_12102026.csv.gz. last 7 stay on soilnode
VERSION="v3"
KEEP_ARCHIVE=7

# morning email. shows 30 days, 40 to be safe
EMAIL_TO="me@school.edu"
export EMAIL_FROM="soilnode <server-account@gmail.com>"
EMAIL_DAYS=40

PARSER="$BASE/scripts/usf2csv.py"

LOG="$BASE/logs/soilnode_$(date +%F).log"
KEEP_LOGS_DAYS=90

MANIFEST_HEADER="run_utc,status,new_name,original_folder,original_name,mp_serial,counter,first_utc,last_utc,n_records,md5_usf,bytes_usf,bytes_gz,note"
