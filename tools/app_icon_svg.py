# Hanna Mart (amber) icon — Hanna series style: rangeen pas-manzar, bareek sunehra daira, sunehre H pillars, beech mein shopping cart.
# Hanna Mart ultra premium icon ki 3 SVG banata hai: python3 tools/app_icon_svg.py app_icon  (phir tools/make_app_icon.sh)
import sys
BARS=[(204,8),(218,4),(228,12),(246,4),(256,8),(270,14),(290,4),(300,8)]
DEFS='''<defs>
 <radialGradient id="bg" cx="50%" cy="34%" r="78%">
  <stop offset="0" stop-color="#E8A126"/><stop offset="0.55" stop-color="#A9620A"/><stop offset="1" stop-color="#4A2603"/>
 </radialGradient>
 <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#FBEFC8"/><stop offset="0.28" stop-color="#E9CD86"/><stop offset="0.62" stop-color="#C99B4A"/><stop offset="1" stop-color="#9C7130"/>
 </linearGradient>
 <linearGradient id="goldEdge" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#F6E2A6"/><stop offset="0.5" stop-color="#C99B4A"/><stop offset="1" stop-color="#F0D696"/>
 </linearGradient>
 <linearGradient id="bar" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#FFF8E6"/><stop offset="1" stop-color="#EAD8AE"/>
 </linearGradient>
 <radialGradient id="glow" cx="50%" cy="50%" r="50%">
  <stop offset="0" stop-color="#F0D696" stop-opacity="0.16"/><stop offset="1" stop-color="#F0D696" stop-opacity="0"/>
 </radialGradient>
 <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.07"/><stop offset="0.55" stop-color="#FFFFFF" stop-opacity="0"/>
 </linearGradient>
 <filter id="shadow" x="-30%" y="-30%" width="160%" height="160%">
  <feGaussianBlur in="SourceAlpha" stdDeviation="10"/><feOffset dy="9" result="b"/>
  <feComponentTransfer><feFuncA type="linear" slope="0.55"/></feComponentTransfer>
  <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
 </filter>
</defs>'''
def bg():
    return ('<rect width="512" height="512" fill="url(#bg)"/>'
            '<rect width="512" height="512" fill="url(#sheen)"/>')
def ring():
    return ('<circle cx="256" cy="256" r="232" fill="none" stroke="url(#goldEdge)" stroke-width="4" opacity="0.75"/>'
            '<circle cx="256" cy="256" r="221" fill="none" stroke="#E2C27D" stroke-width="1.2" opacity="0.35"/>')
def mark():
    s='<circle cx="256" cy="256" r="150" fill="url(#glow)"/><g filter="url(#shadow)">'
    for x in (128,320):
        s+=f'<rect x="{x}" y="112" width="64" height="288" rx="32" fill="url(#gold)"/>'
        s+=f'<rect x="{x+12}" y="134" width="5" height="236" rx="2.5" fill="#FFFFFF" opacity="0.26"/>'
    # Shopping cart (Mart ki pehchaan) — H ke darmiyan, barcode ki jagah.
    s+=('<path d="M196 206 L214 206 L226 280 L300 280" fill="none" stroke="url(#bar)" stroke-width="11" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M218 224 L316 224 L304 266 L228 266 Z" fill="url(#bar)"/>'
        '<rect x="238" y="234" width="6" height="24" rx="3" fill="#A9620A" opacity="0.55"/>'
        '<rect x="258" y="234" width="6" height="24" rx="3" fill="#A9620A" opacity="0.55"/>'
        '<rect x="278" y="234" width="6" height="24" rx="3" fill="#A9620A" opacity="0.55"/>'
        '<circle cx="236" cy="302" r="11" fill="url(#bar)"/><circle cx="292" cy="302" r="11" fill="url(#bar)"/>')
    return s+'</g>'
def svg(body): return f'<?xml version="1.0" encoding="UTF-8"?>\n<svg width="512" height="512" viewBox="0 0 512 512" role="img" aria-label="Hanna Mart icon" xmlns="http://www.w3.org/2000/svg">{DEFS}{body}</svg>\n'
out=sys.argv[1]
open(out+'/hanna_pos_icon.svg','w').write(svg(bg()+ring()+mark()))
# Android adaptive: launcher sirf beech ka ~66% dikhata hai (gol / squircle mask) — H + barcode chhota kar ke
# mehfooz daire ke andar, warna H ke sire kat jate hain. Gol daira bhi (pas-manzar ke saath sunehra kinara).
FG_SCALE=0.70
fg_ring='<circle cx="256" cy="256" r="160" fill="none" stroke="url(#goldEdge)" stroke-width="3" opacity="0.7"/>'
open(out+'/hanna_pos_foreground.svg','w').write(svg(fg_ring+f'<g transform="translate(256 256) scale({FG_SCALE}) translate(-256 -256)">'+mark()+'</g>'))
open(out+'/hanna_pos_background.svg','w').write(svg(bg()))
