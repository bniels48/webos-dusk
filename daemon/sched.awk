# Dusk schedule core. Pure math, no TV access.
# Inputs (-v): sched(sun|fixed) lat lon doy tz(min east of UTC) now(min of day)
#   start end (fixed times, min)  bed(min, -1=off)  skipbed(0|1)  day night bedl (0-100)  ramp(min)  curve(0|1)
# Output "key value" lines: warmth phase sunset sunrise [c0..c95 when curve=1]
function rad(d){ return d * 3.14159265358979 / 180 }
function acos(x){ if(x > 1) x = 1; if(x < -1) x = -1; return atan2(sqrt(1 - x*x), x) }
function hhmm(m){ m = int(m + 0.5) % 1440; if(m < 0) m += 1440; return sprintf("%02d:%02d", int(m/60), m%60) }
function sun(   g, eq, dc, la, arg, ha){
  g  = 2 * 3.14159265358979 / 365 * (doy - 1)
  eq = 229.18 * (0.000075 + 0.001868*cos(g) - 0.032077*sin(g) - 0.014615*cos(2*g) - 0.040849*sin(2*g))
  dc = 0.006918 - 0.399912*cos(g) + 0.070257*sin(g) - 0.006758*cos(2*g) + 0.000907*sin(2*g) - 0.002697*cos(3*g) + 0.00148*sin(3*g)
  la = rad(lat)
  arg = cos(rad(90.833)) / (cos(la) * cos(dc)) - tan2(la, dc)
  polar = 0
  if(arg > 1) polar = -1         # sun never rises
  else if(arg < -1) polar = 1    # sun never sets
  ha = acos(arg) * 180 / 3.14159265358979
  rise = 720 - 4 * (lon + ha) - eq + tz
  set  = 720 - 4 * (lon - ha) - eq + tz
  rise = (rise % 1440 + 1440) % 1440; set = (set % 1440 + 1440) % 1440
}
function tan2(la, dc){ return (sin(la)/cos(la)) * (sin(dc)/cos(dc)) }
function lvl(t,   i, el, best, bi, f){
  t = (t % 1440 + 1440) % 1440
  best = 1e9; bi = 1
  for(i = 1; i <= 3; i++){
    if(ev[i] < 0) continue
    el = (t - ev[i] + 1440) % 1440
    if(el < best){ best = el; bi = i }
  }
  if(best == 1e9) return L0
  f = (ramp <= 0 || best >= ramp) ? 1 : best / ramp
  return pl[bi] + (cl[bi] - pl[bi]) * f
}
function bmix(t,   i, el, best, bi, f){
  # fraction (0-1) of the way into bedtime, used for the bedtime brightness dim
  t = (t % 1440 + 1440) % 1440
  best = 1e9; bi = 1
  for(i = 1; i <= 3; i++){ if(ev[i] < 0) continue; el = (t - ev[i] + 1440) % 1440; if(el < best){ best = el; bi = i } }
  if(best == 1e9 || ev[2] < 0) return 0
  f = (ramp <= 0 || best >= ramp) ? 1 : best / ramp
  if(bi == 2) return f
  if(bi == 3) return 1 - f
  return 0
}
function phase(t,   i, el, best, bi){
  t = (t % 1440 + 1440) % 1440; best = 1e9; bi = 1
  for(i = 1; i <= 3; i++){ if(ev[i] < 0) continue; el = (t - ev[i] + 1440) % 1440; if(el < best){ best = el; bi = i } }
  return (bi == 1) ? "night" : ((bi == 2) ? "bedtime" : "day")
}
BEGIN{
  if(sched == "sun"){ sun(); S = set; R = rise } else { S = start; R = end; polar = 0 }
  L0 = day
  if(polar == 1){ ev[1] = ev[2] = ev[3] = -1; L0 = day }
  else if(polar == -1){ ev[1] = ev[2] = ev[3] = -1; L0 = night }
  else {
    ev[1] = S; ev[3] = R; ev[2] = bed
    if(bed >= 0){
      # bedtime only counts if it falls inside the night (sunset -> sunrise)
      if(((bed - S + 1440) % 1440) >= ((R - S + 1440) % 1440)) ev[2] = -1
    } else ev[2] = -1
    if(skipbed == 1) ev[2] = -1   # "staying up": hold at night level until sunrise
    pl[1] = day;   cl[1] = night
    pl[2] = night; cl[2] = bedl
    pl[3] = (ev[2] >= 0) ? bedl : night; cl[3] = day
    if(ev[2] < 0) pl[3] = night
  }
  printf "warmth %.1f\n", lvl(now)
  printf "bedmix %.3f\n", bmix(now)
  printf "phase %s\n", (ev[1] < 0 && ev[3] < 0) ? ((polar == -1) ? "night" : "day") : phase(now)
  printf "sunset %s\nsunrise %s\n", hhmm(S), hhmm(R)
  if(curve){ for(i = 0; i < 96; i++) printf "c%d %.0f\n", i, lvl(now + i * 15) }
}
