"""Says what the main thread was doing during the slow tasks of a System Trace.

window.m marks each of the engine's tasks with a signpost named "task". The
kernel's own record tells when the thread then ran, was blocked, was preempted
or faulted pages in, which a sampler inside the app can't tell.

Record (after `sh window.sh bench_app.dart`):

  xcrun xctrace record --template 'System Trace' --output run.trace \\
    --env DYLD_LIBRARY_PATH=$PWD/build --launch -- $PWD/build/window - \\
    $E/icudtl.dat $PWD/build/vm-app/assets --measure click,click

Report:  python3 systrace.py run.trace [slow ms, 5.5 by default]

The recording slows the app, so compare its times only with each other.
"""

import bisect
import collections
import os
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


def rows(trace, schema, folder):
    """The rows of a table, each as {column: element}, references resolved."""
    path = os.path.join(folder, schema + '.xml')
    subprocess.run(
        ['xcrun', 'xctrace', 'export', '--input', trace, '--xpath',
         f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]',
         '--output', path],
        check=True, stdout=subprocess.DEVNULL)
    columns, known = [], {}

    def resolve(element):
        if 'ref' in element.attrib:
            return known[element.attrib['ref']]
        if 'id' in element.attrib:
            known[element.attrib['id']] = element
        for i, child in enumerate(element):
            element[i] = resolve(child)
        return element

    for _, element in ET.iterparse(path):
        if element.tag == 'col':
            columns.append(element.findtext('mnemonic'))
        elif element.tag == 'row':
            cells = [resolve(child) for child in element]
            yield {name: None if cell.tag == 'sentinel' else cell
                   for name, cell in zip(columns, cells)}


def tasks_of(trace, folder):
    """[(begin, end)] in ns of the marked tasks, and the thread that ran them."""
    tasks, begin, thread = [], None, None
    marks = []
    for row in rows(trace, 'os-signpost', folder):
        if row['name'] is not None and row['name'].text == 'task':
            marks.append((int(row['time'].text), row['event-type'].get('fmt'),
                          row['thread'].findtext('tid')))
    for at, kind, tid in sorted(marks):
        if kind == 'Begin':
            begin, thread = at, tid
        elif begin is not None and tid == thread:
            tasks.append((begin, at))
            begin = None
    return tasks, thread


def spans_of(trace, schema, column, folder, thread):
    """[(begin, end, what)] of that thread, in order."""
    spans = []
    for row in rows(trace, schema, folder):
        if row['thread'] is None or row['thread'].findtext('tid') != thread:
            continue
        begin = int(row['start'].text)
        spans.append((begin, begin + int(row['duration'].text),
                      row[column].get('fmt')))
    return sorted(spans)


def within(spans, starts, begin, end):
    """The time in ns of each kind of span between begin and end."""
    total = collections.Counter()
    for first, last, what in spans[max(bisect.bisect(starts, begin) - 1, 0):]:
        if first >= end:
            break
        overlap = min(last, end) - max(first, begin)
        if overlap > 0:
            total[what] += overlap
    return total


def listed(total):
    return ', '.join(f'{what} {ns / 1e6:.2f}' for what, ns in
                     total.most_common())


def main():
    trace = sys.argv[1]
    slow = float(sys.argv[2]) if len(sys.argv) > 2 else 5.5
    with tempfile.TemporaryDirectory() as folder:
        tasks, thread = tasks_of(trace, folder)
        if not tasks:
            sys.exit('no marked tasks in the recording')
        states = spans_of(trace, 'thread-state', 'state', folder, thread)
        faults = spans_of(trace, 'virtual-memory', 'operation', folder, thread)
    state_starts = [span[0] for span in states]
    fault_starts = [span[0] for span in faults]
    longest = sorted(tasks, key=lambda task: task[0] - task[1])
    over = [t for t in longest if (t[1] - t[0]) / 1e6 >= slow]
    print(f'{len(tasks)} tasks, {len(over)} of {slow} ms or more; '
          f'longest {(longest[0][1] - longest[0][0]) / 1e6:.2f} ms')
    for begin, end in over[:12] or longest[:5]:
        print(f'  at {begin / 1e9:7.3f} s, {(end - begin) / 1e6:5.2f} ms: '
              f'{listed(within(states, state_starts, begin, end))}'
              f' | faults: '
              f'{listed(within(faults, fault_starts, begin, end)) or "none"}')
    everything = collections.Counter()
    for begin, end in tasks:
        everything += within(states, state_starts, begin, end)
    print(f'all tasks together, ms: {listed(everything)}')


if __name__ == '__main__':
    main()
