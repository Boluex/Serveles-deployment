```bash
#!/bin/bash

set -e

BUCKET_NAME="blog-bucket"

echo "====> Creating bucket $BUCKET_NAME"
awslocal s3 mb s3://$BUCKET_NAME

echo "====> Remove public access block on $BUCKET_NAME"
awslocal s3api put-public-access-block \
  --bucket $BUCKET_NAME \
  --public-access-block-configuration "BlockPublicAcls=false,BlockPublicPolicy=false,IgnorePublicAcls=false,RestrictPublicBuckets=false"

echo "====> Making bucket publicly readable"
awslocal s3api put-bucket-policy \
  --bucket $BUCKET_NAME \
  --policy file://infra_2/bucket-policy.json

echo "====> Copying index.html to the bucket"
awslocal s3 cp frontend_2/index.html s3://$BUCKET_NAME

echo "====> Enable Website hosting"
awslocal s3api put-bucket-website \
  --bucket $BUCKET_NAME \
  --website-configuration '{
    "IndexDocument": {
      "Suffix": "index.html"
    },
    "ErrorDocument": {
      "Key": "error.html"
    }
  }'

echo "====> Accessing the website by curling"
curl http://localhost:4566/$BUCKET_NAME/index.html

echo "====> Creating the table"
awslocal dynamodb create-table \
  --cli-input-json file://infra_2/table-definition.json

echo "====> Adding sample data"
awslocal dynamodb batch-write-item \
  --request-items file://infra_2/sample-data.json

echo "====> Setting up lambda permission and role"

echo "Creating role with trust policy"
read -r -p "Role name: " role_name

awslocal iam create-role \
  --role-name $role_name \
  --assume-role-policy-document file://infra_2/trust-policy.json

echo "Attaching execution policy"

awslocal iam put-role-policy \
  --role-name $role_name \
  --policy-name lambda-execution-policy \
  --policy-document file://infra_2/execution-role.json

echo "====> Creating Lambda function"

awslocal lambda create-function \
  --function-name blog-function \
  --runtime python3.11 \
  --handler handler.handler \
  --zip-file fileb://lambda_2/function.zip \
  --role arn:aws:iam::000000000000:role/$role_name \
  --timeout 30 \
  --memory-size 128

echo "====> Testing Lambda"

awslocal lambda invoke \
  --function-name blog-function \
  --payload '{"httpMethod":"GET"}' \
  response.json

cat response.json

echo "====> Creating API Gateway"

read -r -p "Your REST API name: " api_name

API_ID=$(awslocal apigateway create-rest-api \
  --name "$api_name" \
  --query id \
  --output text)

echo "API ID: $API_ID"

ROOT_ID=$(awslocal apigateway get-resources \
  --rest-api-id $API_ID \
  --query "items[0].id" \
  --output text)

echo "Root Resource ID: $ROOT_ID"

echo "====> Creating resource /posts"

RESOURCE_ID=$(awslocal apigateway create-resource \
  --rest-api-id $API_ID \
  --parent-id $ROOT_ID \
  --path-part posts \
  --query id \
  --output text)

echo "Resource ID: $RESOURCE_ID"

echo "====> Creating GET method"

awslocal apigateway put-method \
  --rest-api-id $API_ID \
  --resource-id $RESOURCE_ID \
  --http-method GET \
  --authorization-type NONE

echo "====> Connecting API Gateway to Lambda"

awslocal apigateway put-integration \
  --rest-api-id $API_ID \
  --resource-id $RESOURCE_ID \
  --http-method GET \
  --type AWS_PROXY \
  --integration-http-method POST \
  --uri arn:aws:apigateway:us-east-1:lambda:path/2015-03-31/functions/arn:aws:lambda:us-east-1:000000000000:function:blog-function/invocations

echo "====> Deploying API"

awslocal apigateway create-deployment \
  --rest-api-id $API_ID \
  --stage-name prod

echo "====> Updating frontend with API URL"

API_URL="http://localhost:4566/restapis/$API_ID/prod/_user_request_/posts"

sed -i "s|API_URL_PLACEHOLDER|$API_URL|g" frontend_2/index.html

echo "====> Uploading updated frontend"

awslocal s3 sync frontend_2/ s3://$BUCKET_NAME

echo "========================================="
echo "Provisioning Complete!"
echo "========================================="
echo "Bucket Website:"
echo "http://localhost:4566/$BUCKET_NAME/index.html"
echo
echo "API Endpoint:"
echo "$API_URL"

