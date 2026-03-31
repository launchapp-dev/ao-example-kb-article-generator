#!/usr/bin/env bash
# compute-deflection.sh
# For each published KB article, counts tickets on matching topics before and
# after the article's publication date, then computes deflection rate.

set -euo pipefail

mkdir -p data/effectiveness

python3 << 'PYEOF'
import json
from datetime import datetime, timedelta

with open('kb/index.json') as f:
    index = json.load(f)

with open('data/ticket-store.json') as f:
    store = json.load(f)

tickets = store.get('tickets', [])
articles = index.get('articles', [])

metrics = []

for article in articles:
    pub_date_str = article.get('created_at')
    if not pub_date_str:
        continue

    try:
        pub_date = datetime.fromisoformat(pub_date_str.replace('Z', '+00:00')).replace(tzinfo=None)
    except:
        continue

    article_tags = set(article.get('tags', []))
    article_category = article.get('category', '').lower()
    article_topic_words = [w for w in article.get('topic', '').lower().split() if len(w) > 4]

    # Define comparison windows (same length before and after)
    window_days = 30
    before_start = pub_date - timedelta(days=window_days)
    after_end = pub_date + timedelta(days=window_days)

    tickets_before = 0
    tickets_after = 0

    for ticket in tickets:
        resolved_at_str = ticket.get('resolved_at')
        if not resolved_at_str:
            continue
        try:
            resolved_at = datetime.fromisoformat(resolved_at_str.replace('Z', '+00:00')).replace(tzinfo=None)
        except:
            continue

        # Check if ticket is related to this article's topic
        ticket_tags = set(ticket.get('tags', []))
        ticket_subject = ticket.get('subject', '').lower()
        ticket_category = ticket.get('category', '').lower()

        tag_overlap = len(article_tags & ticket_tags) > 0
        topic_match = any(word in ticket_subject for word in article_topic_words)
        category_match = ticket_category == article_category

        if not (tag_overlap or topic_match or (category_match and tag_overlap)):
            continue

        if before_start <= resolved_at < pub_date:
            tickets_before += 1
        elif pub_date <= resolved_at <= after_end:
            tickets_after += 1

    # Compute deflection rate
    if tickets_before > 0:
        deflection_rate = round((tickets_before - tickets_after) / tickets_before, 3)
    elif tickets_after == 0:
        deflection_rate = 0.0  # No data either way
    else:
        deflection_rate = -1.0  # Tickets increased after article

    metrics.append({
        'article_id': article.get('id'),
        'article_slug': article.get('slug'),
        'topic': article.get('topic'),
        'category': article.get('category'),
        'published_at': pub_date_str,
        'window_days': window_days,
        'tickets_before': tickets_before,
        'tickets_after': tickets_after,
        'deflection_rate': deflection_rate,
        'computed_at': datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%SZ')
    })

# Sort by deflection rate descending
metrics.sort(key=lambda x: x['deflection_rate'], reverse=True)

output = {
    'metrics': metrics,
    'article_count': len(metrics),
    'computed_at': datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%SZ')
}

with open('data/effectiveness/metrics.json', 'w') as f:
    json.dump(output, f, indent=2)

if metrics:
    avg = sum(m['deflection_rate'] for m in metrics) / len(metrics)
    print(f"Computed deflection for {len(metrics)} articles. Average deflection rate: {avg:.1%}")
else:
    print("No articles found to compute deflection for.")
PYEOF
