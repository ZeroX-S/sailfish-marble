#!/usr/bin/env python3
"""Audit observed control packets without equating entry counts with audio quality."""
import argparse
import collections
import hashlib
import json
from pathlib import Path


def analyze(path):
    raw = Path(path).read_bytes()
    lines = raw.decode().splitlines()
    headers = [line for line in lines if line.startswith('packet_diag=')]
    assert len(headers) == 1, 'expected one capture header'
    header = dict(part.split('=', 1) for part in headers[0].split('|'))
    records = []
    hexadecimal = {'token', 'address_id', 'map', 'status', 'md_status', 'flags'}
    for line in lines:
        if not line.startswith('seq='):
            continue
        row = dict(part.split('=', 1) for part in line.split('|'))
        assert row['kind'] in {'tx-entry', 'rx-entry'}
        for key, value in row.items():
            if key != 'kind':
                row[key] = int(value, 16 if key in hexadecimal else 10)
        assert row['seq'] == len(records), 'non-contiguous record sequence'
        records.append(row)
    assert len(records) == int(header['records']), 'incomplete exported prefix'
    outstanding = collections.defaultdict(collections.deque)
    unmatched = []
    reused = []
    matched = []
    max_outstanding = 0
    current_outstanding = 0
    counts = collections.Counter()
    status = collections.Counter()
    metadata_status = collections.Counter()
    token_length_mismatch = []
    for row in records:
        tx = row['kind'] == 'tx-entry'
        counts[row['kind']] += 1
        if tx:
            key = (row['src_domain'], row['src'], row['dst_domain'], row['dst'],
                   row['token'], row['address_id'], row['map'])
            if outstanding[key]:
                reused.append(row['seq'])
            outstanding[key].append(row)
            current_outstanding += 1
            if row['len'] != row['token'] >> 16:
                token_length_mismatch.append(row['seq'])
        else:
            key = (row['dst_domain'], row['dst'], row['src_domain'], row['src'],
                   row['token'], row['address_id'], row['map'])
            status[f"{row['status']:08x}"] += 1
            metadata_status[f"{row['md_status']:08x}"] += 1
            if outstanding[key]:
                sent = outstanding[key].popleft()
                current_outstanding -= 1
                matched.append({'tx_seq': sent['seq'], 'rx_seq': row['seq'],
                                'entry_delta_ns': row['ns'] - sent['ns'],
                                'status': f"{row['status']:08x}"})
            else:
                unmatched.append(row['seq'])
        max_outstanding = max(max_outstanding, current_outstanding)
    residual = [row['seq'] for queue in outstanding.values() for row in queue]
    return {
        'source': str(path), 'sha256': hashlib.sha256(raw).hexdigest(),
        'header': header, 'records': len(records), 'counts': dict(counts),
        'data_status_counts': dict(status), 'metadata_status_counts': dict(metadata_status),
        'matched_entry_pairs': len(matched), 'maximum_outstanding_entries': max_outstanding,
        'response_without_observed_matching_entry': unmatched,
        'entry_reuses_still_outstanding_key': reused,
        'uncompleted_entries_at_export': sorted(residual),
        'TX_length_differs_from_token_upper16': token_length_mismatch,
        'ns_range': [records[0]['ns'], records[-1]['ns']] if records else None,
        'matched_entry_delta_ns_range': [min(v['entry_delta_ns'] for v in matched),
                                         max(v['entry_delta_ns'] for v in matched)] if matched else None,
        'nonzero_data_status_records': [row['seq'] for row in records
                                        if row['kind'] == 'rx-entry' and row['status']],
        'boundary_and_semantic_limits': [
            'TX is send-function entry, not a successful-send receipt.',
            'RX is core callback entry before FE acceptance; no PCM contents were read.',
            'Unmatched RX may predate capture; residual TX may complete after export.',
            'Reused tuple identities across graph lifetimes can be ambiguous.',
            'RX len is encoded token upper16, not an independently reported byte count.',
            'Nonzero statuses need stream-stop/lifecycle and user-hearing correlation.',
            'This audit never assigns a clean/noisy acoustic verdict.',
        ],
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    result = analyze(args.capture)
    rendered = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
    if args.output:
        args.output.write_text(rendered)
    else:
        print(rendered, end='')
