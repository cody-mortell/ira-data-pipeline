# USF format notes

first edit: 11-12-2026, last edit: 12-10-2026

There's no published spec for eosMX .USF files. I worked this out from my own files and checked the parser against csvs exported from the Eosense software.

```
python3 soilnode/usf2csv.py <folder> [<folder> ...] out.csv
```

## The file

Plain text. One header line, then one record about every 3 s, separated by spaces.

| field | what |
|---|---|
| 1 | unix time, UTC |
| 2 | chamber serial |
| 3 | chamber type |
| 4 | MX serial |
| 5 | port |
| 6, 7 | state, phase |
| 9 | air temp, C |
| 10 | pressure, kPa |
| 11 | probably RH, % |
| 12 | probably supply voltage |
| 19-23 | soil sensor 1: type, 3, VWC %, temp C, permittivity (-0.000 = no data) |
| 24-28 | soil sensor 2 |
| 34 | probably chamber volume, cm3 |
| 35 | chamber area, cm2 |
| 36 | tubing length, m |
| 37 | unknown |
| 47-55 | 8, then 8 analog voltages |
| 56 on | analyzers: status, then a value and a flag for each variable |

There are two layouts. The header says which one.

| | fields | LI-7820 | LI-850 |
|---|---|---|---|
| A | 65 | N2O ppm, H2O % | CO2 ppm, H2O % |
| B | 73 | 2 extra, N2O ppm, H2O % | 2 extra, CO2 ppm, H2O % |

The extras are probably cell temperature and pressure.

## One closure

The phases are my best guess from the timing and the CO2.

| state | phase | about | what |
|---|---|---|---|
| 1 | 0 | 126 s | pre-purge |
| 11 | 3 | 30 s | closure starts |
| 11 | 1, 13 or 15 | 445 s | closed |
| 11 | 2 | 25 s | closure ends |
| 11 | 0, 12 or 14 | 120 s | post-purge |
| 0 | | 18 s | port switch |

State 10 is sampling with the chamber open.

The csv keeps phase 3 through phase 2. No deadband is taken out.

## Good to know

- A gas value of exactly 0 means the analyzer wasn't reading. It's left in the csv, so filter it out.
- A closure split between two files gets put back together if the gap is under 30 s. If it can't be, partial_measurement = 1.
- Broken lines get skipped. If more than 1% are broken the whole file is skipped.
- If a file has no header, it's only used if the file before or after it has the same layout. format_version says `_noheader`.
- Files with "LI-850" in the header instead of "LI850" are a third layout, which isn't supported (MP20250033, Sep 1-3 2026).
- CH4 is always empty. The column is there to match the Eosense csv.
