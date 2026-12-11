#-----
#morning email: is everything running + quick flux plots, both sites
#first edit: 02152026
#last edit: 12102026
#daily_email.sh runs this
#these are quick linear fluxes to see if things are working, NOT the real ones
#-----

library(dplyr)
library(ggplot2)
library(data.table)

args<-commandArgs(trailingOnly=TRUE)
base<-args[1]
out_dir<-args[2]

now<-as.numeric(Sys.time())
#for testing, pretend it's another day
if (length(args) == 3) now<-as.numeric(as.POSIXct(args[3], tz="UTC"))

#settings
sites<-c("de","nc")
site_names<-c(de="Delaware", nc="North Carolina")
tz<-"America/New_York"
day<-86400
deadband<-120
min_points<-20
collar_cm<-2.75
tube_id_in<-0.17

#noisy n2o = over 50 with r2 under 0.8, same as year 1
noisy_n2o<-50
noisy_r2<-0.8
#flat co2 = lid probably didn't close
flat_co2<-5
flat_r2<-0.5


#keys
plot_key<-data.frame(
  site=rep(c("de","nc"), each=12),
  plot=rep(c(101,102,103,201,202,203,301,302,303,401,402,403), 2),
  trt=rep(c("c","l","e","e","l","c","l","e","c","e","c","l"), 2)
)

chamber_key<-data.frame(
  site=c(rep("de", 17), rep("nc", 12)),
  serial=c("IC20250112","IC20250150","IC20230153","IC20270016","IC20250148",
           "IC20250109","IC20270009","IC20250114","IC20250111","IC20250108",
           "IC20250113","IC20250110","IC20270017","IC20250154","IC20270018",
           "IC20250107","IC20250151",
           "IC20250159","IC20250153","IC20250162","IC20250152","IC20250155",
           "IC20250156","IC20250158","IC20250161","IC20250164","IC20250163",
           "IC20250157","IC20250160"),
  plot=c(101,102,102,102,103,201,201,202,203,301,302,303,303,401,401,402,403,
         101,102,103,201,202,203,301,302,303,401,402,403)
)

#colors
trt_names<-c(c="Fallow", e="Early term.", l="Late term.")
trt_cols<-c(c="#009E73", e="#E69F00", l="#0072B2")
dot_cols<-c(ok="#3B7D4F", warn="#C98A1B", bad="#B8502F")

#best to worst
states<-c("OK","Poor fit","No CO2 rise (lid?)","Analyzer not reading","No closure")
state_cols<-c("grey40","#E3B7A6","#C98A1B","#B8502F","grey93")
names(state_cols)<-states

theme_set(
  theme_classic(base_size=8.5, base_family="Noto Sans") +
    theme(legend.position="top", legend.justification="left", legend.title=element_blank(),
          legend.key.size=unit(9, "pt"), strip.background=element_blank(),
          axis.line=element_line(linewidth=0.25), axis.ticks=element_line(linewidth=0.25))
)


to_date<-function(x) as.POSIXct(x, origin="1970-01-01", tz=tz)

ago<-function(x) {
  h<-(now - x)/3600
  if (h < 48) paste(round(h, 1), "h ago") else paste(round(h/24, 1), "days ago")
}


#flux
#0 = analyzer wasn't reading
slope<-function(time, gas) {
  ok<-time >= deadband & !is.na(gas) & gas != 0
  if (sum(ok) < min_points | n_distinct(gas[ok]) == 1) return(NA)
  coef(lm(gas[ok] ~ time[ok]))[[2]]
}

r2<-function(time, gas) {
  ok<-time >= deadband & !is.na(gas) & gas != 0
  if (sum(ok) < min_points | n_distinct(gas[ok]) == 1) return(NA)
  cor(time[ok], gas[ok])^2
}

most_common<-function(x) as.numeric(names(which.max(table(x))))

#one csv in, one row per closure out
flux_one_file<-function(file, site) {
  d<-fread(file)
  if (nrow(d) == 0) return(data.frame())

  #one pressure for the whole file, the de 301 sensor is way off
  pressure<-median(d$pressure_kPa, na.rm=TRUE)

  d %>%
    rename(id=measurement_id, epoch=`EpochTime(s)`, co2=`CO2(ppm)`, n2o=`N2O(ppm)`) %>%
    filter(state_code == 11, phase_code != 2) %>%
    group_by(id) %>%
    mutate(time=epoch - min(epoch)) %>%
    summarise(
      serial=first(chamber_serial),
      start=min(epoch),
      partial=max(partial_measurement),
      n_rows=n(),
      co2_zero=mean(co2 == 0 | is.na(co2)) > 0.5,
      n2o_zero=mean(n2o == 0 | is.na(n2o)) > 0.5,
      co2_frozen=!co2_zero & n_distinct(co2[co2 != 0]) == 1,
      n2o_frozen=!n2o_zero & n_distinct(n2o[n2o != 0]) == 1,
      st7820=most_common(LI7820_status),
      st850=most_common(LI850_status),
      co2_slope=slope(time, co2),
      co2_r2=r2(time, co2),
      n2o_slope=slope(time, n2o),
      n2o_r2=r2(time, n2o),
      temp_k=mean(air_temp_C, na.rm=TRUE) + 273.15,
      area_m2=first(footprint_cm2)/10000,
      #chamber + collar + tubing, L
      volume=first(chamber_volume_cm3)/1000 + first(footprint_cm2)*collar_cm/1000 +
        2*first(tubing_length_m)*pi*(tube_id_in*0.0254/2)^2*1000
    ) %>%
    mutate(
      site=site,
      mol=pressure*volume/(8.314*temp_k),
      co2=co2_slope*mol/area_m2*12.011*3600/1000,   #mg C m-2 h-1
      n2o=n2o_slope*mol/area_m2*28.014*3600         #ug N m-2 h-1
    ) %>%
    select(site, id, serial, start, partial, n_rows, co2_zero, n2o_zero, co2_frozen, n2o_frozen,
           st7820, st850, co2, co2_r2, n2o, n2o_r2)
}


#last 30 days of closures. saves the fluxes for each file so it only does the new ones
get_flux<-function(site) {
  save_dir<-file.path(base, "flux", site)
  dir.create(save_dir, recursive=TRUE, showWarnings=FALSE)

  fl<-data.frame()
  for (f in list.files(file.path(base, "csv", site), pattern="csv$", full.names=TRUE)) {
    #start time is in the file name. 38 because some files are a week long
    stamp<-strsplit(basename(f), "_")[[1]][3]
    start<-as.numeric(as.POSIXct(stamp, format="%Y%m%dT%H%MZ", tz="UTC"))
    if (is.na(start) | start < now - 38*day | start > now) next

    saved<-file.path(save_dir, basename(f))
    if (!file.exists(saved)) fwrite(flux_one_file(f, site), saved)
    if (file.size(saved) > 10) fl<-bind_rows(fl, fread(saved))
  }
  if (nrow(fl) == 0) return(fl)

  fl %>%
    filter(start >= now - 30*day, start <= now) %>%
    distinct(id, .keep_all=TRUE) %>%
    left_join(chamber_key, by=c("site","serial")) %>%
    left_join(plot_key, by=c("site","plot")) %>%
    mutate(
      co2_flat=!is.na(co2) & co2_r2 < flat_r2 & abs(co2) < flat_co2,
      n2o_noisy=!is.na(n2o) & abs(n2o) > noisy_n2o & n2o_r2 < noisy_r2,
      state=case_when(
        n2o_zero | n2o_frozen ~ "Analyzer not reading",
        co2_flat ~ "No CO2 rise (lid?)",
        is.na(n2o) | n2o_noisy ~ "Poor fit",
        TRUE ~ "OK")
    )
}


#status table
#each check is one row: ok, warn or bad
check<-function(what, value, level) data.frame(what=what, value=as.character(value), level=level)

reading<-function(x) {
  x<-x[!is.na(x) & x != 0]
  if (length(x) == 0) return("no readings (zeros)")
  if (n_distinct(x) == 1) return("FROZEN (one value)")
  "reading"
}

list_or_none<-function(x) if (length(x) == 0) "none" else paste(sort(x), collapse=", ")

get_status<-function(site, fl) {
  s<-data.frame()

  #is the MX alive, from the snapshot
  snap<-data.frame()
  snap_file<-file.path(out_dir, paste0(site, "_latest.csv"))
  if (file.exists(snap_file)) snap<-fread(snap_file)
  if (nrow(snap) == 0) {
    s<-rbind(s, check("MX last logged", "no snapshot on the drive", "bad"))
  } else {
    last<-max(snap$`EpochTime(s)`)
    h<-(now - last)/3600
    n2o<-reading(snap$`N2O(ppm)`)
    co2<-reading(snap$`CO2(ppm)`)
    s<-rbind(s,
      check("MX last logged", ago(last), if (h < 7) "ok" else if (h < 13) "warn" else "bad"),
      check("LI-7820 (N2O) now", n2o, if (n2o == "reading") "ok" else "bad"),
      check("LI-850 (CO2) now", co2, if (co2 == "reading") "ok" else "bad"))
  }

  #are files getting to soilnode
  m<-data.frame()
  m_file<-file.path(base, "manifest", paste0(site, "_manifest.csv"))
  if (file.exists(m_file)) m<-fread(m_file, colClasses="character") %>% filter(status == "written")
  if (nrow(m) == 0) {
    s<-rbind(s, check("Newest file on soilnode", "none", "bad"))
  } else {
    last<-max(as.numeric(as.POSIXct(m$last_utc, tz="UTC")))
    h<-(now - last)/3600
    s<-rbind(s, check("Newest file on soilnode", paste("ends", ago(last)),
                      if (h < 13) "ok" else if (h < 25) "warn" else "bad"))
  }

  #closures in the last 24 h
  d<-fl
  if (nrow(d) > 0) d<-filter(fl, start >= now - day)
  if (nrow(d) == 0) {
    s<-rbind(s, check("Closures, last 24 h", "none", "bad"))
  } else {
    chambers<-n_distinct(d$plot)
    n2o_pct<-round(100*mean(d$state == "OK"))
    co2_pct<-round(100*mean(!is.na(d$co2) & !d$co2_flat))
    codes<-unique(d$st7820[d$st7820 != 0])
    no_n2o<-setdiff(plot_key$plot, d$plot[d$state == "OK"])
    flat<-d %>% group_by(plot) %>% summarise(flat=mean(co2_flat)) %>% filter(flat > 0.5)

    s<-rbind(s,
      check("Closures, last 24 h", paste(nrow(d), "on", chambers, "chambers"), if (chambers == 12) "ok" else "warn"),
      check("Usable N2O fluxes", paste0(n2o_pct, "%"), if (n2o_pct > 80) "ok" else if (n2o_pct > 50) "warn" else "bad"),
      check("Usable CO2 fluxes", paste0(co2_pct, "%"), if (co2_pct > 80) "ok" else if (co2_pct > 50) "warn" else "bad"),
      check("LI-7820 status codes", list_or_none(codes), if (length(codes) == 0) "ok" else "warn"),
      check("Chambers with no good N2O", list_or_none(no_n2o),
            if (length(no_n2o) == 0) "ok" else if (length(no_n2o) <= 2) "warn" else "bad"),
      check("Chambers not sealing?", list_or_none(flat$plot), if (nrow(flat) == 0) "ok" else "warn"))
  }

  #restarts + LI-7820 notes
  notes<-list.files(file.path(base, "restarts"), pattern=paste0("^", site, "_.*txt$"), recursive=TRUE, full.names=TRUE)
  notes<-notes[as.numeric(file.mtime(notes)) > now - day]
  text<-"none"
  if (length(notes) > 0) text<-paste(sapply(notes, readLines, n=1), collapse="<br>")
  rbind(s, check("MX notes, last 24 h", text, if (length(notes) == 0) "ok" else "warn"))
}


#graphing!
#clock time for the 24 h plot, dates for the others
time_labels<-function(x) {
  hours<-as.numeric(difftime(max(x, na.rm=TRUE), min(x, na.rm=TRUE), units="hours"))
  if (hours <= 24) format(x, "%H:%M", tz=tz) else format(x, "%b %d", tz=tz)
}

#dots = every closure, lines = treatment means
flux_figure<-function(site, fl) {
  windows<-c("Last 24 hours","Last 7 days","Last 30 days")
  days<-c(1, 7, 30)
  bins<-c(3, 12, 24)*3600
  gases<-c("N[2]*O~(mu*g~N~m^-2~h^-1)", "CO[2]~(mg~C~m^-2~h^-1)")

  pts<-data.frame()
  edges<-data.frame()
  for (i in 1:3) {
    w<-filter(fl, start >= now - days[i]*day, !is.na(trt))
    n2o<-w %>% filter(state == "OK") %>% mutate(gas=gases[1], flux=n2o)
    co2<-w %>% filter(!is.na(co2), !co2_flat) %>% mutate(gas=gases[2], flux=co2)
    x<-bind_rows(n2o, co2) %>%
      mutate(window=windows[i], width=bins[i], bin=floor(start/width)*width + width/2)
    pts<-bind_rows(pts, x)
    #so empty time still shows up
    edges<-bind_rows(edges, data.frame(window=windows[i], gas=rep(gases, each=2), start=c(now - days[i]*day, now)))
  }

  if (nrow(pts) == 0) return()

  #plot means first, then treatment. new piece = gap in the line
  means<-pts %>%
    group_by(window, gas, trt, width, bin, plot) %>%
    summarise(flux=mean(flux), .groups="drop") %>%
    group_by(window, gas, trt, width, bin) %>%
    summarise(flux=mean(flux), .groups="drop") %>%
    group_by(window, gas, trt) %>%
    mutate(piece=cumsum(bin - lag(bin, default=first(bin)) > width))

  pts$window<-factor(pts$window, levels=windows)
  means$window<-factor(means$window, levels=windows)
  edges$window<-factor(edges$window, levels=windows)
  pts$gas<-factor(pts$gas, levels=gases)
  means$gas<-factor(means$gas, levels=gases)
  edges$gas<-factor(edges$gas, levels=gases)

  p<-ggplot() +
    geom_hline(yintercept=0, colour="grey82", linewidth=0.3) +
    geom_blank(data=edges, aes(to_date(start), 0)) +
    geom_point(data=pts, aes(to_date(start), flux, colour=trt), size=0.5, alpha=0.3, stroke=0) +
    geom_line(data=means, aes(to_date(bin), flux, colour=trt, group=paste(trt, piece)), linewidth=0.55) +
    facet_grid(gas ~ window, scales="free", switch="y", labeller=labeller(gas=label_parsed)) +
    scale_colour_manual(values=trt_cols, labels=trt_names) +
    scale_x_datetime(labels=time_labels) +
    guides(colour=guide_legend(override.aes=list(size=2, alpha=1))) +
    labs(x=NULL, y=NULL) +
    theme(strip.placement="outside", panel.spacing.x=unit(16, "pt"))
  ggsave(file.path(out_dir, paste0(site, "_flux.png")), p, width=7.6, height=4.3, dpi=200)
}


#every chamber for the last week, 3 h blocks, best closure in the block
grid_figure<-function(site, fl) {
  block<-3*3600
  g<-expand.grid(bin=seq(floor((now - 7*day)/block), floor(now/block))*block,
                 plot=unique(plot_key$plot))
  g$state<-"No closure"

  if (nrow(fl) > 0) {
    for (i in 1:nrow(g)) {
      x<-fl$state[fl$plot %in% g$plot[i] & floor(fl$start/block)*block == g$bin[i]]
      if (length(x) > 0) g$state[i]<-states[min(match(x, states))]
    }
  }

  g<-left_join(g, plot_key[plot_key$site == site, ], by="plot")
  g$state<-factor(g$state, levels=states)
  g$label<-paste(g$plot, g$trt)

  p<-ggplot(g, aes(to_date(bin + block/2), label, fill=state)) +
    geom_tile(colour="white", linewidth=0.2, show.legend=TRUE) +
    scale_fill_manual(values=state_cols, drop=FALSE) +
    scale_x_datetime(date_breaks="1 day", date_labels="%b %d", expand=c(0, 0)) +
    scale_y_discrete(limits=rev) +
    labs(x=NULL, y=NULL) +
    theme(axis.line=element_blank(), axis.ticks.y=element_blank())
  ggsave(file.path(out_dir, paste0(site, "_grid.png")), p, width=7.6, height=2.6, dpi=200)
}


#run it
status<-list()
word<-c()
for (site in sites) {
  fl<-get_flux(site)
  s<-get_status(site, fl)
  status[[site]]<-s

  word[site]<-"OK"
  if ("warn" %in% s$level) word[site]<-"look"
  if ("bad" %in% s$level) word[site]<-"CHECK"

  grid_figure(site, fl)
  if (nrow(fl) > 0) {
    flux_figure(site, fl)
    fwrite(fl, file.path(out_dir, paste0(site, "_closures_30d.csv")))
  }
}


#the email
subject<-paste0("Chambers ", format(to_date(now), "%a %b %d"), ": DE ", word["de"], ", NC ", word["nc"])
writeLines(subject, file.path(out_dir, "subject.txt"))

#the site with more checks has the rows in the right order
rows<-status$de$what
if (nrow(status$nc) > nrow(status$de)) rows<-status$nc$what

table<-paste0("<tr><td></td><td><b>DE ", word["de"], "</b></td><td><b>NC ", word["nc"], "</b></td></tr>")
for (r in rows) {
  table<-paste0(table, "<tr><td style='color:#555;'>", r, "</td>")
  for (site in sites) {
    x<-filter(status[[site]], what == r)
    dot<-""
    if (nrow(x) == 1) dot<-paste0("<span style='color:", dot_cols[x$level], ";'>&#9679;</span> ", x$value)
    table<-paste0(table, "<td>", dot, "</td>")
  }
  table<-paste0(table, "</tr>")
}

html<-paste0("<html><body style='font-family:Helvetica,Arial,sans-serif;color:#222;max-width:760px;'>",
             "<h2>Chamber QAQC</h2>",
             "<table cellpadding='5' style='font-size:13px;'>", table, "</table>")
for (site in sites) {
  html<-paste0(html, "<h3>", site_names[site], "</h3>")
  if (file.exists(file.path(out_dir, paste0(site, "_flux.png")))) {
    html<-paste0(html, "<img src='cid:", site, "_flux.png' width='760' style='width:100%;'>")
  }
  html<-paste0(html, "<img src='cid:", site, "_grid.png' width='760' style='width:100%;'>")
}
html<-paste0(html, "<p style='font-size:11px;color:#888;'>Dots are single closures, lines are treatment means. ",
             "Quick linear fits after a ", deadband, " s deadband, not the real fluxes.</p></body></html>")
writeLines(html, file.path(out_dir, "report.html"))
