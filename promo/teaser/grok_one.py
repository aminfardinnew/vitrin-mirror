import sys, json, subprocess, time, os
name, prompt = sys.argv[1], sys.argv[2]
OUT = os.path.expanduser('~/BezelClone/promo/teaser/grok')
KN = '/tmp/gknown'
def js(code):
    open('/tmp/gx.js','w').write(code)
    return subprocess.run(['/tmp/vm-js2.sh','grok.com','/tmp/gx.js'],capture_output=True,text=True).stdout.strip()
known = set(open(KN).read().split()) if os.path.exists(KN) else set()
allv = "JSON.stringify([...document.querySelectorAll('video')].map(v=>v.currentSrc||v.src).filter(Boolean))"
js("(()=>{location.href='https://grok.com/imagine';return 1})()"); time.sleep(9)
for s in json.loads(js(allv) or '[]'): known.add(s)
print(js("""(()=>{const ce=document.querySelector('[contenteditable=true]');if(!ce)return 'no editor';ce.focus();document.execCommand('selectAll');document.execCommand('insertText',false,%s);setTimeout(()=>{[...document.querySelectorAll('button')].find(e=>e.getAttribute('aria-label')=='Submit').click()},700);return 'sent'})()""" % json.dumps(prompt)))
src = None
for i in range(60):
    time.sleep(6)
    r = js("JSON.stringify([...document.querySelectorAll('video')].filter(v=>v.duration>0).map(v=>v.currentSrc||v.src).filter(Boolean))")
    new = [s for s in json.loads(r or '[]') if s not in known]
    if new: src = new[0]; break
if not src: print('timeout', name); sys.exit(1)
time.sleep(4)
dl = os.path.expanduser('~/Downloads/%s.mp4' % name)
if os.path.exists(dl): os.remove(dl)
js("""(()=>{fetch(%s,{credentials:'include'}).then(r=>r.blob()).then(b=>{const a=document.createElement('a');a.href=URL.createObjectURL(b);a.download=%s;document.body.appendChild(a);a.click();a.remove()});return 1})()""" % (json.dumps(src), json.dumps(name+'.mp4')))
for i in range(30):
    time.sleep(2)
    if os.path.exists(dl) and os.path.getsize(dl) > 100000: break
time.sleep(2)
os.rename(dl, f'{OUT}/{name}.mp4')
known.add(src); open(KN,'w').write('\n'.join(known))
print('saved', name, os.path.getsize(f'{OUT}/{name}.mp4'))
