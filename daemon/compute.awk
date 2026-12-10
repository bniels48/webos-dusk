# Dusk row math. -v night ndim -v w(0-100 warmth) bm(0-1 bedtime mix) dimon dimlvl(0-100) bl(original backlight)
# base: m p ct rg gg bg ro go bo   -> prints the JSON settings fragment for the row
function cl(v){ v = (v < 0) ? int(v - 0.5) : int(v + 0.5); if(v > 50) v = 50; if(v < -50) v = -50; return v }
BEGIN{
  # warmth anchors: 0 = none, 50 = nighttime look, 100 = bedtime look
  split("0 0 0 0 0 0", A0, " "); split("50 0 -50 0 0 0", A1, " "); split("50 -38 -50 7 -32 -50", A2, " ")
  if(w < 0) w = 0; if(w > 100) w = 100
  for(i = 1; i <= 6; i++){
    if(w <= 50) d[i] = A0[i] + (A1[i] - A0[i]) * (w / 50)
    else d[i] = A1[i] + (A2[i] - A1[i]) * ((w - 50) / 50)
  }
  rg2 = cl(rg + d[1]); gg2 = cl(gg + d[2]); bg2 = cl(bg + d[3])
  ro2 = cl(ro + d[4]); go2 = cl(go + d[5]); bo2 = cl(bo + d[6])
  meth = (w > 0) ? "2" : m
  # backlight cut: night level (ramps in with warmth) blending into the bedtime level
  nf = (night > 0) ? w / night : (w > 0 ? 1 : 0); if(nf > 1) nf = 1
  bv = (dimon == 1) ? dimlvl : ndim
  r = ndim * nf * (1 - bm) + bv * bm
  nb = int(bl * (1 - r / 100) + 0.5)
  printf "\"whiteBalanceMethod\":\"%s\",\"whiteBalanceColorTemperature\":\"%s\",\"colorTemperature\":%d,", meth, p, ct
  printf "\"whiteBalanceRedGain\":%d,\"whiteBalanceGreenGain\":%d,\"whiteBalanceBlueGain\":%d,", rg2, gg2, bg2
  printf "\"whiteBalanceRedOffset\":%d,\"whiteBalanceGreenOffset\":%d,\"whiteBalanceBlueOffset\":%d,\"backlight\":%d", ro2, go2, bo2, nb
}
