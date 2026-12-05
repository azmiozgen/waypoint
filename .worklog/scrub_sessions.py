"""
Copies the Claude Code session logs for this project into .worklog/sessions, with
paths, emails, account IDs and personal details removed.

Nothing identifying is written in this file. Identifiers come from the machine (home
directory, user, host), from git (author name and email, GitHub owner), from the logs'
own account fields, and from an optional git-ignored list of extra terms, one per line:
.worklog/scrub-terms.local

Usage: python3 .worklog/scrub_sessions.py
"""

import getpass
import json
import re
import shutil
import socket
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / '.worklog' / 'sessions'
TERMS = REPO / '.worklog' / 'scrub-terms.local'
ID_FIELDS = ('accountUuid', 'organizationUuid', 'userID', 'userId')
DOC_ID = re.compile(r'(?:minted|slug)\\*"\s*:\s*\\*"([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f-]{22})')
ALLOWED_EMAIL_DOMAINS = ('example.com', 'example.org', 'github.com')
EMAIL = re.compile(r'[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,}')
PATTERNS = [
    (re.compile(r'sk-ant-[A-Za-z0-9_-]{20,}'), '<redacted-key>'),
    (re.compile(r'(?<![A-Za-z])u_[A-Za-z0-9]{20,}'), '<user-id>'),
    (re.compile(r'\breq_[A-Za-z0-9]{10,}'), '<request-id>'),
    (re.compile(r'(https://(preview\.)?claude\.ai/(code/)?artifact/)[^\s"\'\\)>\]]+'),
     r'\1<private>'),
    (re.compile(r'/tmp/claude-\d+(/[^\s"\'\\]*?/scratchpad)?'), '<tmp>'),
]


def git(*args):
    result = subprocess.run(['git', '-C', str(REPO), *args], capture_output=True, text=True)
    return result.stdout.strip()


def project_logs():
    """The Claude Code project folder for this checkout's parent directory."""
    slug = re.sub(r'[^A-Za-z0-9]', '-', str(REPO.parent))
    folder = Path.home() / '.claude' / 'projects' / slug
    if not folder.is_dir():
        sys.exit(f'No session logs at {folder}')
    return folder


def collect_ids(paths):
    """Account IDs from the logs' own fields, and the IDs of private docs and artifacts."""
    ids = {}
    for path in paths:
        for line in path.read_text().splitlines():
            for field in ID_FIELDS:
                ids.update(dict.fromkeys(re.findall(rf'"{field}":"([^"]+)"', line), '<account-id>'))
            ids.update(dict.fromkeys(DOC_ID.findall(line), '<doc-id>'))
    return ids


def literal_terms(ids):
    """Literal strings to replace, longest first so a full name wins over its parts."""
    home = str(Path.home())
    user = getpass.getuser()
    name = git('config', 'user.name')
    owner = re.search(r'github\.com[:/]([^/]+)/', git('remote', 'get-url', 'origin') or '')
    terms = {
        home: '~',
        home.replace('/', '-'): '-home-user',
        socket.gethostname(): '<host>',
        git('config', 'user.email'): '<email>',
        name: '<name>',
    }
    terms.update({part: '<name>' for part in name.split() if len(part) >= 4})
    if owner:
        terms[owner.group(1)] = '<github-user>'
    terms.update(ids)
    if TERMS.exists():
        extra = (line.strip() for line in TERMS.read_text().splitlines())
        terms.update({line: '<redacted>' for line in extra if line and not line.startswith('#')})
    terms[user] = 'user'
    return sorted(((k, v) for k, v in terms.items() if k), key=lambda kv: -len(kv[0]))


def allowed_email(address):
    return address.rsplit('@', 1)[1].lower().endswith(ALLOWED_EMAIL_DOMAINS)


def scrubber(terms):
    def email(match):
        return match.group(0) if allowed_email(match.group(0)) else '<email>'

    def scrub(text):
        for pattern, replacement in PATTERNS:
            text = pattern.sub(replacement, text)
        text = EMAIL.sub(email, text)
        for term, replacement in terms:
            text = text.replace(term, replacement)
        return text

    return scrub


def walk(value, scrub):
    if isinstance(value, str):
        return scrub(value)
    if isinstance(value, list):
        return [walk(item, scrub) for item in value]
    if isinstance(value, dict):
        return {scrub(key): walk(item, scrub) for key, item in value.items()}
    return value


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, list):
        for item in value:
            yield from strings(item)
    elif isinstance(value, dict):
        for key, item in value.items():
            yield key
            yield from strings(item)


def leaks_in(path, terms):
    """Terms, foreign emails or keys left in a written file, checked on decoded strings."""
    text = path.read_text()
    if path.suffix == '.jsonl':
        decoded = [s for line in text.splitlines() for s in strings(json.loads(line))]
    else:
        decoded = [text]
    found = []
    for value in decoded:
        found += [t for t in terms if t in value]
        found += [m.group(0) for m in EMAIL.finditer(value) if not allowed_email(m.group(0))]
        found += re.findall(r'sk-ant-[A-Za-z0-9_-]{20,}', value)
    return found


def write(source, target, scrub):
    target.parent.mkdir(parents=True, exist_ok=True)
    if source.suffix in ('.jsonl', '.json'):
        lines = source.read_text().splitlines()
        if source.suffix == '.json':
            lines = [json.dumps(json.loads(source.read_text()))]
        out = [json.dumps(walk(json.loads(line), scrub), ensure_ascii=False)
               for line in lines if line.strip()]
        target.write_text('\n'.join(out) + '\n')
    else:
        target.write_text(scrub(source.read_text()))


def main():
    folder = project_logs()
    sources = [p for p in folder.rglob('*') if p.is_file() and 'memory' not in p.parts]
    terms = literal_terms(collect_ids(p for p in sources if p.suffix == '.jsonl'))
    scrub = scrubber(terms)
    if OUT.exists():
        shutil.rmtree(OUT)
    for source in sources:
        write(source, OUT / scrub(str(source.relative_to(folder))), scrub)

    checked = [term for term, _ in terms if len(term) >= 4 and term != '~']
    for path in OUT.rglob('*'):
        if path.is_file() and (found := leaks_in(path, checked)):
            sys.exit(f'Leak in {path.relative_to(REPO)}: {len(found)} term(s) remain')
    count = sum(1 for p in OUT.rglob('*') if p.is_file())
    print(f'Wrote {count} scrubbed file(s) to {OUT.relative_to(REPO)}')


if __name__ == '__main__':
    main()
