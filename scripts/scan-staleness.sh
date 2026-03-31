#!/usr/bin/env bash
# scan-staleness.sh
# Compares each KB article's last_updated against recent ticket patterns.
# Flags articles as stale candidates if new tickets appeared on the same topic
# after the article was last updated.

set -euo pipefail

KB_INDEX="kb/index.json"
TICKET_STORE="data/ticket-store.json"
CONFIG="config/kb-config.yaml"
OUTPUT="data/stale-candidates.json"

# Read staleness threshold from config (default 30 days)
THRESHOLD_DAYS=$(python3 -c "
import sys
try:
    import re
    with open('$CONFIG') as f:
        content = f.read()
    m = re.search(r'staleness_threshold_days:\s*(\d+)', content)
    print(m.group(1) if m else '30')
except:
    print('30')
")

CUTOFF_DATE=$(python3 -c "
from datetime import datetime, timedelta
cutoff = datetime.utcnow() - timedelta(days=$THRESHOLD_DAYS)
print(cutoff.strftime('%Y-%m-%dT%H:%M:%SZ'))
")

echo "Scanning for articles not updated since before $CUTOFF_DATE..."

# Use python3 for the staleness analysis
python3 << 'PYEOF'
import json
import sys
from datetime import datetime

with open('kb/index.json') as f:
    index = json.load(f)

with open('data/ticket-store.json') as f:
    store = json.load(f)

import os
threshold_days = int(os.popen("grep staleness_threshold_days config/kb-config.yaml | awk '{print $2}'").read().strip() or "30")
cutoff = datetime.utcnow()

candidates = []

for article in index.get('articles', []):
    last_updated_str = article.get('last_updated') or article.get('created_at')
    if not last_updated_str:
        continue

    try:
        last_updated = datetime.fromisoformat(last_updated_str.replace('Z', '+00:00')).replace(tzinfo=None)
    except:
        continue

    age_days = (cutoff - last_updated).days
    if age_days < threshold_days:
        continue  # Article is recent enough

    # Check if any tickets on this topic appeared after the article was last updated
    article_tags = set(article.get('tags', []))
    article_topic = article.get('topic', '').lower()

    recent_tickets_on_topic = []
    for ticket in store.get('tickets', []):
        resolved_at_str = ticket.get('resolved_at')
        if not resolved_at_str:
            continue
        try:
            resolved_at = datetime.fromisoformat(resolved_at_str.replace('Z', '+00:00')).replace(tzinfo=None)
        except:
            continue

        if resolved_at <= last_updated:
            continue  # Ticket predates or matches article — not new

        # Check topic overlap
        ticket_tags = set(ticket.get('tags', []))
        ticket_subject = ticket.get('subject', '').lower()
        ticket_category = ticket.get('category', '').lower()
        article_category = article.get('category', '').lower()

        tag_overlap = len(article_tags & ticket_tags) > 0
        topic_in_subject = any(word in ticket_subject for word in article_topic.split() if len(word) > 4)
        category_match = ticket_category == article_category

        if tag_overlap or topic_in_subject or category_match:
            recent_tickets_on_topic.append(ticket.get('id'))

    if recent_tickets_on_topic:
        candidates.append({
            'article_id': article.get('id'),
            'article_slug': article.get('slug'),
            'topic': article.get('topic'),
            'last_updated': last_updated_str,
            'age_days': age_days,
            'new_ticket_count': len(recent_tickets_on_topic),
            'sample_ticket_ids': recent_tickets_on_topic[:5]
        })

output = {
    'stale_candidates': sorted(candidates, key=lambda x: x['new_ticket_count'], reverse=True),
    'total_candidates': len(candidates),
    'scanned_at': cutoff.strftime('%Y-%m-%dT%H:%M:%SZ')
}

with open('data/stale-candidates.json', 'w') as f:
    json.dump(output, f, indent=2)

print(f"Found {len(candidates)} stale candidate(s) out of {len(index.get('articles', []))} articles.")
PYEOF
