#!/usr/bin/env python3
# prints the compile errors of a failed build log as github annotations (::error), each with a few lines
# of the compiler's context. github keeps 10 error annotations per step, so the rest go into the last one.
import re
import sys

ESCAPES = re.compile(r'\x1b\[[0-9;?]*[A-Za-z]|\x1b\]8;;.*?(?:\x1b\\|\x07)|\]8;;[^\]\\]*\\?')
LOCATED = re.compile(r'^(\S+?\.(?:swift|m|mm|c|cc|cpp|h|hpp)):(\d+):(\d+): error: (.*)$')


def escape(text):
    return text.replace('%', '%25').replace('\r', '').replace('\n', '%0A')


def main():
    with open(sys.argv[1], encoding='utf-8', errors='replace') as f:
        lines = [ESCAPES.sub('', line.rstrip('\n')) for line in f]
    # the timestamp prefix github adds is not in the tee'd file, but strip one if present.
    lines = [re.sub(r'^\d{4}-\d\d-\d\dT[\d:.]+Z ', '', line) for line in lines]

    reports = []
    seen = set()
    for index, line in enumerate(lines):
        match = LOCATED.match(line)
        if match:
            key = (match.group(1), match.group(2), match.group(4))
            if key in seen:
                continue
            seen.add(key)
            context = lines[index + 1:index + 9]
            reports.append((match.group(1), match.group(2), match.group(3), match.group(4), context))
        elif line.startswith('ERROR: ') and 'Build did NOT complete' not in line and len(reports) < 40:
            key = ('', '', line)
            if key not in seen:
                seen.add(key)
                reports.append((None, None, None, line[len('ERROR: '):], lines[index + 1:index + 4]))

    if not reports:
        tail = '\n'.join(lines[-40:])
        print('::error title=build failed (no compile error found)::' + escape(tail))
        return

    # bazel's own "ERROR:" lines only repeat which target failed; keep them only when the compiler said nothing.
    if any(report[0] for report in reports):
        reports = [report for report in reports if report[0]]

    for path, line, column, message, context in reports[:9]:
        body = message + '\n' + '\n'.join(context)
        if path:
            print('::error file=%s,line=%s,col=%s,title=%s::%s' % (path, line, column, escape(path + ':' + line), escape(body)))
        else:
            print('::error title=bazel::%s' % escape(body))
    rest = reports[9:]
    if rest:
        body = '\n'.join(('%s:%s: %s' % (p, l, m)) if p else m for p, l, c, m, _ in rest)
        print('::error title=%d more errors::%s' % (len(rest), escape(body)))


if __name__ == '__main__':
    main()
