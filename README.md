# ira-data-pipeline

first edit: 02-20-2026, last edit: 12-10-2026

Gets soil gas chamber data from two field sites (Delaware and North Carolina) to the lab. I designed this and run it for my dissertation, and wrote the code with help from Claude.

Each site has an Eosense eosMX multiplexer (MX) running 12 chambers, with LI-COR N2O and CO2 analyzers. The MX uploads to Google Drive over cell data, and a lab server (soilnode) does the rest.

```
MX         every 6 h     zip finished files, rename, upload
           every 15 min  check the N2O analyzer is connected
           every boot    leave a note that it restarted
soilnode   every hour    download new files, check, parse to csv
           every 10 min  email any notes from the MX
           7:40 am       email with status + flux plots
```

## Folders

```
mx/         scripts for the multiplexer
soilnode/   scripts for the server, usf2csv.py is the parser
tools/      usf_to_gz.py, for zipping + renaming old files
docs/       setup.md = how to set it up, usf2csv.md = notes on the USF file format
```

## File names

```
de_MP20250033_20261120T1300Z_0123.USF.gz
site, MX serial, time of the first record (UTC), file number
```

Each site also has a manifest, a csv with one row per raw file.

## Using it

Start with docs/setup.md. You need rclone, Python 3.9+, R (dplyr, ggplot2, data.table) and msmtp. Paths and emails go in config.sh, and the plots and chambers are at the top of daily_email.R.

There's no published spec for USF files, so the parser is based on my own. It skips any layout it doesn't know.

The fluxes in the email are quick linear fits for checking the system, not final numbers.

## License

MIT, see LICENSE.
