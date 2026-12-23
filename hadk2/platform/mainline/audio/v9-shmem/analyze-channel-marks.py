#!/usr/bin/env python3
"""Locate manual taps in the 12-second R3 reference, explicitly retaining silent gaps.

The cursor is not an acoustic capture. Do not transfer a tap to the preceding
channel just because it occurred in a gap.
"""
import argparse
from pathlib import Path
import json

TONE_MS = 1200
CELL_MS = 2000
GAP_MS = 400
SEQUENCE = ('L', 'R', 'LR') * 2

def identify(pos):
    if 0 <= pos < len(SEQUENCE)*CELL_MS:
        i,offset=divmod(pos,CELL_MS)
        if GAP_MS <= offset < GAP_MS+TONE_MS:
            return i
    return -1

def locate(marker):
    pos=int(marker['player_ms'])
    display=int(marker['position_ms'])
    i=identify(pos)
    if i!=int(marker['segment']):
        raise ValueError('App cursor and marker disagree')
    result = {'cursor_ms':pos,'display_ms':display,'mark':marker['mark'],'segment':i,
              'at_tap':SEQUENCE[i] if i>=0 else 'zero',
              'source_peak_dbfs_approx':None if i<0 else (-40 if i<3 else -20)}
    if i<0:
        prior=[j for j in range(6) if j*CELL_MS+GAP_MS+TONE_MS<=pos]
        if prior:
            j=prior[-1]
            result.update(previous=SEQUENCE[j],after_end_ms=pos-(j*CELL_MS+GAP_MS+TONE_MS))
    else:
        result.update(from_start_ms=pos-(i*CELL_MS+GAP_MS),to_end_ms=i*CELL_MS+GAP_MS+TONE_MS-pos,
                      cursor_pair_min_from_start_ms=min(display,pos)-(i*CELL_MS+GAP_MS))
    return result

def analyze(session):
    points=[locate(m) for m in session['markers'] if m.get('playing')=='1' and m.get('player_ms') is not None]
    scored=[p for p in points if p['segment']>=0]
    noise=[p for p in scored if p['mark']=='noise']
    return {
        'run_id':session['id'],'complete':session['complete'],'all_six_slots_observed':session['all_channel_segments'],
        'source_cells':[dict(index=i,source=side,start_ms=i*CELL_MS+GAP_MS,end_ms_exclusive=i*CELL_MS+GAP_MS+TONE_MS,
            marks=[p['mark'] for p in scored if p['segment']==i]) for i,side in enumerate(SEQUENCE)],
        'points':points,
        'noise_taps_during_tone':len(noise),
        'noise_taps_during_tone_with_right_active':sum('R' in p['at_tap'] for p in noise),
        'clear_taps_during_tone':sum(p['mark']=='clear' for p in scored),
        'silent_gap_taps':len(points)-len(scored),
        'left_only_unlabeled':not any(p['at_tap']=='L' for p in scored),
        'min_noise_onset_margin_two_cursors_ms':min((p['cursor_pair_min_from_start_ms'] for p in noise),default=None),
        'delay_sensitivity':[{'assumed_backward_shift_ms':shift,
            'source_at_noise_taps':['zero' if (idx:=identify(p['cursor_ms']-shift))<0 else SEQUENCE[idx] for p in points if p['mark']=='noise'],
            'source_at_clear_taps':['zero' if (idx:=identify(p['cursor_ms']-shift))<0 else SEQUENCE[idx] for p in points if p['mark']=='clear']}
            for shift in (0,250,500,625,800,1000)],
        'qualifier':'Offsets are hypothetical, not measured. An unmarked tone is not a positive observation. The cursor identifies source data, not which speaker made a noise.'
    }

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('input',type=Path)
    obj=json.loads(parser.parse_args().input.read_text())
    print(json.dumps({'boot_id':obj['boot_id'],'comparisons':[analyze(r) for r in obj['sessions'] if r.get('kind')=='channels']}, indent=2))
