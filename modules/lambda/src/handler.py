import json
import boto3
import uuid
import os
from datetime import datetime, timezone

dynamodb = boto3.resource('dynamodb')
table    = dynamodb.Table(os.environ['DYNAMODB_TABLE'])
ses      = boto3.client('ses')

NOTIFY_EMAIL = os.environ.get('NOTIFY_EMAIL')
SENDER_EMAIL = os.environ.get('SENDER_EMAIL')


def send_notification(item):
    """Email the site owner about a new message. Never fails the request."""
    if not NOTIFY_EMAIL or not SENDER_EMAIL:
        return
    try:
        text = (
            f"New message from your portfolio site\n\n"
            f"Name:    {item['name']}\n"
            f"Email:   {item['email']}\n"
            f"Subject: {item['subject']}\n"
            f"Sent:    {item['created_at']}\n\n"
            f"{item['message']}\n"
        )
        ses.send_email(
            Source=f'Portfolio Contact <{SENDER_EMAIL}>',
            Destination={'ToAddresses': [NOTIFY_EMAIL]},
            ReplyToAddresses=[item['email']],
            Message={
                'Subject': {'Data': f"[Portfolio] {item['subject']} - {item['name']}"[:200]},
                'Body': {'Text': {'Data': text}},
            },
        )
    except Exception as e:
        print(f'Notification email failed: {str(e)}')

def lambda_handler(event, context):
    headers = {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Headers': 'Content-Type',
        'Access-Control-Allow-Methods': 'POST,OPTIONS'
    }

    if event.get('httpMethod') == 'OPTIONS':
        return {'statusCode': 200, 'headers': headers, 'body': ''}

    try:
        body = json.loads(event.get('body', '{}'))

        required = ['name', 'email', 'message']
        for field in required:
            if not body.get(field):
                return {
                    'statusCode': 400,
                    'headers': headers,
                    'body': json.dumps({'error': f'Missing field: {field}'})
                }

        item = {
            'id':         str(uuid.uuid4()),
            'name':       body['name'],
            'email':      body['email'],
            'subject':    body.get('subject') or 'No subject',
            'message':    body['message'],
            'created_at': datetime.now(timezone.utc).isoformat(),
        }
        table.put_item(Item=item)
        send_notification(item)

        return {
            'statusCode': 200,
            'headers': headers,
            'body': json.dumps({'message': 'Contact saved successfully'})
        }

    except Exception as e:
        print(f'Error: {str(e)}')
        return {
            'statusCode': 500,
            'headers': headers,
            'body': json.dumps({'error': 'Internal server error'})
        }