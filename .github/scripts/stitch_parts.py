"""Stitch back-to-back screenrecord parts into one constant-30fps video per journey.
Each part is placed at its real start time (from the recseg events); gaps are filled with the last frame."""
import os, subprocess, sys, glob
out, ev = sys.argv[1], sys.argv[2]
events = [l.split(' ', 1) for l in open(ev).read().splitlines() if ' ' in l]
starts = {}
for t, e in events:
    k = e.split()
    if k[0] == 'rec_start': starts[k[1]] = {'t0': float(t), 'parts': {}}
    if k[0] == 'recseg' and k[1] in starts: starts[k[1]]['parts'][int(k[2])] = float(t)
for n, info in starts.items():
    files = sorted(glob.glob(f'{out}/parts/{n}_p*.mp4'), key=lambda f: int(f.rsplit('_p', 1)[1][:-4]))
    if not files: continue
    cfr = []
    for f in files:
        k = int(f.rsplit('_p', 1)[1][:-4])
        off = info['parts'].get(k, info['t0']) - info['t0']
        c = f[:-4] + '_cfr.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-i', f, '-vf', 'setpts=PTS-STARTPTS,fps=30', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '16', '-pix_fmt', 'yuv420p', c], check=True)
        d = float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', c], capture_output=True, text=True).stdout)
        cfr.append((off, d, c))
    # pad each part to reach the next part's start
    padded = []
    for i, (off, d, c) in enumerate(cfr):
        nxt = cfr[i + 1][0] if i + 1 < len(cfr) else off + d
        gap = max(0.0, nxt - (off + d))
        lead = off if i == 0 else 0.0
        p = c[:-4] + '_pad.mp4'
        vf = f'tpad=start_mode=clone:start_duration={lead:.3f}:stop_mode=clone:stop_duration={gap:.3f}'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-i', c, '-vf', vf, '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '16', '-pix_fmt', 'yuv420p', p], check=True)
        padded.append(p)
    lst = f'{out}/parts/{n}.txt'
    open(lst, 'w').write(''.join(f"file '{os.path.abspath(p)}'\n" for p in padded))
    subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lst, '-c', 'copy', f'{out}/videos/{n}.mp4'], check=True)
    print('stitched', n, len(files), 'parts')
subprocess.run(['rm', '-rf', f'{out}/parts'])
