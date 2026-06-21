import os
import json
import logging
import boto3
from decimal import Decimal

logger = logging.getLogger()
logger.setLevel(logging.INFO)


# =========================================
# HANDLE DYNAMODB DECIMAL TYPES
# =========================================
class DecimalEncoder(json.JSONEncoder):

    def default(self, obj):

        if isinstance(obj, Decimal):

            if obj % 1 == 0:
                return int(obj)

            else:
                return float(obj)

        return super().default(obj)


# =========================================
# DYNAMODB CONNECTION
# =========================================
dynamodb = boto3.resource(
    'dynamodb',
    endpoint_url='http://172.17.0.2:4566',
    region_name='us-east-1',
    aws_access_key_id='test',
    aws_secret_access_key='test'
)

table = dynamodb.Table(os.environ.get('TABLE_NAME', 'cdk-blog'))


# =========================================
# MAIN HANDLER
# =========================================
def handler(event, context):

    logger.info(f"Event received: {json.dumps(event)}")

    try:

        http_method = event.get('httpMethod')

        # =========================================
        # GET ALL BLOGS
        # =========================================
        if http_method == "GET":

            result = table.scan()

            items = result.get('Items', [])

            return response(200, {
                'items': items,
                'count': len(items)
            })

        # =========================================
        # CREATE BLOG POST
        # =========================================
        elif http_method == "POST":

            body = json.loads(event['body'])

            item = {
                'postId': body['postId'],
                'created_at': body['created_at'],
                'title': body['title'],
                'content': body['content'],
                'author': body['author']
            }

            table.put_item(Item=item)

            return response(201, {
                'message': 'Post created successfully',
                'post': item
            })

        # =========================================
        # UPDATE BLOG POST
        # =========================================
        elif http_method == "PUT":

            body = json.loads(event['body'])

            table.update_item(

                Key={
                    'postId': body['postId'],
                    'created_at': body['created_at']
                },

                UpdateExpression='SET title = :t, content = :c, author = :a',

                ExpressionAttributeValues={
                    ':t': body['title'],
                    ':c': body['content'],
                    ':a': body['author']
                }

            )

            return response(200, {
                'message': 'Post updated successfully'
            })

        # =========================================
        # METHOD NOT ALLOWED
        # =========================================
        else:

            return response(405, {
                'error': f'Method {http_method} not allowed'
            })

    except Exception as e:

        logger.error(str(e))

        return response(500, {
            'error': str(e)
        })


# =========================================
# RESPONSE FUNCTION
# =========================================
def response(status_code, body):

    return {
        'statusCode': status_code,

        'headers': {
            'Content-Type': 'application/json',
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET,POST,PUT,OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type'
        },

        'body': json.dumps(body, cls=DecimalEncoder)
    }
