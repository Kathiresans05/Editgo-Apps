# EDITGO --- SOLO DEVELOPER MASTER DEVELOPMENT PLAN

## End-to-End Production Blueprint --- From Day 1 to Production

> **Project:** On-Demand Video Editing Marketplace\
> **Developer Model:** Solo Developer\
> **Repository Model:** Monorepo\
> **Applications:** User App, Editor App, Admin Portal\
> **Core Backend:** Java 21 + Spring Boot 3.x\
> **Primary Database:** PostgreSQL\
> **Cache / Queue:** Redis + Kafka (introduced progressively)\
> **Storage:** AWS S3\
> **Media Processing:** FFmpeg + worker architecture\
> **Deployment:** Docker → AWS → Kubernetes (production scaling phase)

------------------------------------------------------------------------

# 1. IMPORTANT ARCHITECTURE DECISIONS

## 1.1 One developer

This project is intentionally planned for **one developer**.

Therefore:

-   Do not build every microservice on Day 1.
-   Do not introduce Kubernetes before the application is stable.
-   Do not introduce Kafka everywhere before event flows are understood.
-   Do not create unnecessary abstractions.
-   Build a modular monolith first.
-   Extract workers/services only when a real workload requires them.

The architecture must be **production-ready in direction**, but
**solo-developer-friendly in implementation**.

------------------------------------------------------------------------

# 2. APPLICATION SEPARATION

There are three completely separate applications.

``` text
USER
 └── user_app

EDITOR
 ├── editor_app_mobile
 └── editor_portal_web

ADMIN
 ├── admin_portal_web
 └── admin_app_mobile (optional later)
```

There is **NO "Switch to Editor Mode"** inside the User application.

There is **NO "Switch to Admin Mode"** inside the User application.

There is **NO common role selector** in the UI.

Each application has its own login flow, navigation, API client and
permission boundary.

------------------------------------------------------------------------

# 3. RBAC DECISION

## RBAC is NOT used as a shared role system.

The original blueprint used one unified backend with:

``` text
ROLE_USER
ROLE_EDITOR
ROLE_ADMIN
```

For this version, that approach is intentionally removed.

Instead:

``` text
User App
   ↓
User API

Editor App
   ↓
Editor API

Admin Portal
   ↓
Admin API
```

The applications are separated at the product and API boundary.

## Important security rule

Removing RBAC does NOT mean removing authentication or authorization.

Each application still requires authentication.

Example:

``` text
User JWT
   ↓
User API authentication
```

``` text
Editor JWT
   ↓
Editor API authentication
```

``` text
Admin JWT
   ↓
Admin API authentication
```

The backend validates that the token belongs to the expected
application/account system.

This is **application-specific authorization**, not one global
role-switching RBAC system.

------------------------------------------------------------------------

# 4. HIGH-LEVEL PRODUCT VISION

EditGo is not just a Fiverr-like editor marketplace.

The long-term product is:

> A real-time on-demand video post-production platform where customers
> upload footage, receive dynamic pricing and delivery ETA, get
> automatically matched with suitable editors, collaborate through
> revisions, receive verified final exports, and track payment and
> delivery status.

Core engines:

``` text
Authentication
      ↓
Order Engine
      ↓
Video Analysis Engine
      ↓
Pricing Engine
      ↓
ETA Engine
      ↓
Editor Matching Engine
      ↓
Editing Workflow
      ↓
Revision Engine
      ↓
Quality Gate
      ↓
Final Delivery
      ↓
Payout Engine
```

------------------------------------------------------------------------

# 5. CORE USER JOURNEY

``` text
Register
   ↓
Login
   ↓
Create New Project
   ↓
Upload Video
   ↓
Video Analysis
   ↓
Duration / Resolution / Format detected
   ↓
Select Category
   ↓
Select Editing Requirements
   ↓
Enter Instructions
   ↓
Voice Instructions
   ↓
System calculates Price
   ↓
System calculates ETA
   ↓
Payment
   ↓
Order Created
   ↓
Editor Matching
   ↓
Editor Accepts
   ↓
Editing Started
   ↓
Draft Uploaded
   ↓
Customer Review
   ↓
Revision OR Approval
   ↓
Quality Gate
   ↓
Final Export
   ↓
Customer Download
   ↓
Editor Payout
   ↓
Order Completed
```

------------------------------------------------------------------------

# 6. PRODUCT MODULES

## USER APP

### Authentication

-   Phone/email registration
-   Login
-   OTP/password flow
-   Forgot password
-   Session management
-   Logout

### Profile

-   Name
-   Email
-   Phone
-   Profile image
-   Saved addresses
-   Payment history

### Home

-   New Project
-   Active Orders
-   Recent Projects
-   Categories
-   Subscription
-   Offers

### Project Creation

-   Upload video
-   Detect duration
-   Detect resolution
-   Detect file size
-   Select category
-   Select editing style
-   Add instructions
-   Record voice instruction
-   Add reference links
-   Select speed
-   Preview estimated price
-   Preview ETA

### Order

-   Payment
-   Order status
-   Editor assigned
-   Live ETA
-   Chat
-   Draft preview
-   Revision request
-   Approval
-   Final download

### History

-   Completed
-   Cancelled
-   Refunded
-   Previous versions

------------------------------------------------------------------------

# 7. EDITOR APP

## Authentication

Editor registration is a separate flow.

Editor onboarding:

``` text
Register
   ↓
Profile
   ↓
KYC
   ↓
Skills
   ↓
Portfolio
   ↓
Verification
   ↓
Approval
   ↓
Editor Dashboard
```

## Editor Dashboard

Show:

-   Available jobs
-   Accepted jobs
-   In-progress jobs
-   Revision jobs
-   Completed jobs
-   Earnings
-   Performance score
-   Availability

## Job Details

Editor can view:

-   Category
-   Raw video
-   Duration
-   Resolution
-   Instructions
-   Voice note
-   Reference links
-   Deadline
-   Estimated payout

## Editing Workflow

``` text
Available
   ↓
Accept
   ↓
In Progress
   ↓
Upload Draft
   ↓
Customer Review
   ↓
Revision
   ↓
Final Upload
```

------------------------------------------------------------------------

# 8. ADMIN PORTAL

Admin is a separate product.

No user/editor switching.

## Admin Dashboard

Real-time command center:

``` text
Active Orders
Active Editors
Orders Today
Revenue Today
Pending Payments
Pending Refunds
Failed Media Jobs
Average Delivery Time
Revision Rate
Editor Performance
System Health
```

## Admin Modules

### User Management

-   Search users
-   View profile
-   Order history
-   Payment history
-   Suspend account

### Editor Management

-   Applications
-   KYC status
-   Skill verification
-   Portfolio
-   Approval
-   Suspension
-   Performance
-   Payouts

### Order Management

-   Search orders
-   Order timeline
-   Current editor
-   Reassign editor
-   Cancel
-   Refund
-   Force status correction

### Pricing Management

-   Base price
-   Per-second price
-   Complexity multiplier
-   Express surcharge
-   Category pricing

### Payment Management

-   Payments
-   Refunds
-   Failed payments
-   Settlement records

### Media Operations

-   Upload failures
-   FFmpeg failures
-   Processing queue
-   Storage usage

### Reports

-   Revenue
-   Orders
-   Editors
-   Customers
-   Delivery SLA
-   Revisions

------------------------------------------------------------------------

# 9. MONOREPO STRUCTURE

``` text
editgo/
│
├── apps/
│   │
│   ├── user_app/
│   │   ├── lib/
│   │   │   ├── core/
│   │   │   ├── config/
│   │   │   ├── auth/
│   │   │   ├── home/
│   │   │   ├── projects/
│   │   │   ├── orders/
│   │   │   ├── chat/
│   │   │   ├── profile/
│   │   │   └── payments/
│   │   └── pubspec.yaml
│   │
│   ├── editor_app/
│   │   ├── lib/
│   │   │   ├── core/
│   │   │   ├── auth/
│   │   │   ├── onboarding/
│   │   │   ├── jobs/
│   │   │   ├── active_orders/
│   │   │   ├── revisions/
│   │   │   ├── earnings/
│   │   │   └── profile/
│   │   └── pubspec.yaml
│   │
│   └── admin_portal/
│       ├── lib/
│       │   ├── core/
│       │   ├── auth/
│       │   ├── dashboard/
│       │   ├── users/
│       │   ├── editors/
│       │   ├── orders/
│       │   ├── payments/
│       │   ├── refunds/
│       │   ├── pricing/
│       │   ├── media/
│       │   └── reports/
│       └── pubspec.yaml
│
├── packages/
│   ├── shared_models/
│   ├── shared_ui/
│   ├── api_client/
│   ├── networking/
│   ├── storage/
│   └── utilities/
│
├── backend/
│   ├── src/main/java/com/editgo/
│   │
│   ├── common/
│   ├── user/
│   ├── editor/
│   ├── admin/
│   ├── order/
│   ├── project/
│   ├── payment/
│   ├── pricing/
│   ├── matching/
│   ├── media/
│   ├── notification/
│   ├── chat/
│   ├── revision/
│   ├── payout/
│   └── analytics/
│
├── workers/
│   ├── media-worker/
│   ├── thumbnail-worker/
│   └── quality-worker/
│
├── infrastructure/
│   ├── docker/
│   ├── nginx/
│   ├── terraform/
│   ├── kubernetes/
│   └── monitoring/
│
├── docs/
│   ├── architecture/
│   ├── api/
│   ├── database/
│   ├── deployment/
│   └── testing/
│
├── docker-compose.yml
├── README.md
└── .gitignore
```

------------------------------------------------------------------------

# 10. TECHNOLOGY STACK

## Frontend

``` text
Flutter
Dart
Riverpod / Bloc
Dio
WebSocket
Secure Storage
```

Flutter is used for:

-   User Mobile
-   Editor Mobile
-   Editor Web
-   Admin Web

------------------------------------------------------------------------

# 11. BACKEND

``` text
Java 21
Spring Boot 3.x
Spring Web
Spring Security
Spring Data JPA
Hibernate
Bean Validation
WebSocket
Flyway
JUnit
Mockito
Testcontainers
```

Even without global RBAC, Spring Security is still required for
authentication and endpoint protection.

------------------------------------------------------------------------

# 12. DATABASE

Primary:

``` text
PostgreSQL
```

Tables:

``` text
users
user_profiles

editor_profiles
editor_skills
editor_portfolios
editor_kyc

projects
project_files

orders
order_items
order_events

order_versions
revision_requests

payments
refunds
payouts

pricing_rules
categories

notifications
chat_rooms
chat_messages

media_jobs
media_assets
quality_checks

subscriptions
coupons

audit_logs
```

------------------------------------------------------------------------

# 13. CORE DATABASE RELATIONSHIP

``` text
USER
 │
 ├── PROJECT
 │      │
 │      └── PROJECT_FILES
 │
 └── ORDER
        │
        ├── ORDER_EVENTS
        ├── ORDER_VERSIONS
        ├── REVISION_REQUESTS
        ├── PAYMENT
        ├── CHAT
        └── MEDIA_JOBS

EDITOR
 │
 ├── EDITOR_PROFILE
 ├── EDITOR_SKILLS
 ├── EDITOR_PORTFOLIO
 ├── EDITOR_KYC
 └── PAYOUTS
```

------------------------------------------------------------------------

# 14. VIDEO STORAGE ARCHITECTURE

Do NOT upload large video files through the Spring Boot server.

Use:

``` text
Flutter
   ↓
Spring Boot requests upload URL
   ↓
Pre-signed S3 URL
   ↓
Flutter uploads directly to S3
   ↓
S3 Event
   ↓
Media Worker
   ↓
FFmpeg
   ↓
Metadata
Proxy
Thumbnail
Quality information
   ↓
Backend updates project
```

Benefits:

-   Less backend memory usage
-   Better scalability
-   Faster uploads
-   Lower server bandwidth
-   Easier horizontal scaling

------------------------------------------------------------------------

# 15. S3 STORAGE STRUCTURE

``` text
editgo-production/
│
├── raw/
│   └── {projectId}/
│
├── proxy/
│   └── {projectId}/
│
├── thumbnails/
│   └── {projectId}/
│
├── drafts/
│   └── {orderId}/
│
├── final/
│   └── {orderId}/
│
├── voice-notes/
│   └── {orderId}/
│
└── documents/
    └── {editorId}/
```

------------------------------------------------------------------------

# 16. VIDEO PROCESSING PIPELINE

``` text
UPLOAD
  ↓
VALIDATE
  ↓
READ METADATA
  ↓
DURATION
RESOLUTION
CODEC
FILE SIZE
FPS
AUDIO
  ↓
GENERATE PROXY
  ↓
GENERATE THUMBNAIL
  ↓
UPDATE PROJECT
  ↓
PRICE ENGINE
  ↓
ETA ENGINE
```

------------------------------------------------------------------------

# 17. PRICING ENGINE

Initial formula:

``` text
Total Price =
Base Price
+
(Duration × Rate)
× Complexity Multiplier
+
Express Surcharge
```

Example:

``` text
Base = ₹30

Duration = 45 seconds
Rate = ₹2/second

Complexity:
Captions = 1.2x
Motion Graphics = 1.5x
Color Grade = 1.3x

Express = additional charge
```

Do not hard-code these values in Flutter.

The backend owns pricing rules.

------------------------------------------------------------------------

# 18. DYNAMIC ETA ENGINE

Initial model:

``` text
ETA =
Base Processing Time
+
Editing Complexity
+
Raw Duration Factor
+
Editor Queue Delay
+
Delivery Buffer
```

Example:

``` text
Base = 5 minutes
Raw duration = 30 sec
Editing factor = 20 min
Queue = 10 min
Buffer = 5 min

ETA = 40 minutes
```

Later, the system can use historical editor performance.

------------------------------------------------------------------------

# 19. EDITOR MATCHING ENGINE

Editor matching considers:

``` text
Skill Match
+
Category Match
+
Current Workload
+
Availability
+
Performance Score
+
Average Completion Time
+
Customer Requirements
```

Example:

``` text
Order:
Reel
Motion Graphics
Express
30 sec

Candidate A
Skill: 95%
Queue: 1
Rating: 4.8

Candidate B
Skill: 90%
Queue: 4
Rating: 4.9

Candidate A wins.
```

------------------------------------------------------------------------

# 20. EDITOR PERFORMANCE SCORE

Maintain:

``` text
Quality Score
On-Time Score
Revision Score
Customer Satisfaction
Completion Rate
Cancellation Rate
```

Generate:

``` text
Editor Reliability Score
```

This score affects future matching.

------------------------------------------------------------------------

# 21. ORDER STATE MACHINE

Do NOT allow random status changes.

``` text
CREATED
   ↓
PAYMENT_PENDING
   ↓
PAID
   ↓
MATCHING
   ↓
ASSIGNED
   ↓
ACCEPTED
   ↓
IN_PROGRESS
   ↓
DRAFT_SUBMITTED
   ↓
CUSTOMER_REVIEW
   ├── REVISION_REQUESTED
   │       ↓
   │   IN_PROGRESS
   │
   └── APPROVED
           ↓
      QUALITY_CHECK
           ↓
      FINAL_RENDER
           ↓
      COMPLETED
```

Failure states:

``` text
CANCELLED
REFUND_PENDING
REFUNDED
MEDIA_FAILED
```

------------------------------------------------------------------------

# 22. ORDER EVENT SYSTEM

Every major order action generates an event.

``` text
ORDER_CREATED
PAYMENT_SUCCESS
VIDEO_UPLOADED
VIDEO_ANALYZED
MATCHING_STARTED
EDITOR_ASSIGNED
EDITOR_ACCEPTED
EDIT_STARTED
DRAFT_SUBMITTED
REVISION_REQUESTED
REVISION_SUBMITTED
CUSTOMER_APPROVED
QUALITY_CHECK_PASSED
FINAL_RENDER_COMPLETED
ORDER_COMPLETED
PAYOUT_CREATED
```

This gives:

-   audit trail
-   debugging
-   analytics
-   notifications
-   timeline
-   future event-driven architecture

------------------------------------------------------------------------

# 23. REVISION SYSTEM

Every delivery has a version.

``` text
V1
 ↓
Customer feedback
 ↓
V2
 ↓
Customer feedback
 ↓
V3
 ↓
Approved
```

Each version stores:

``` text
version_number
video_url
created_by
created_at
notes
status
```

------------------------------------------------------------------------

# 24. TIMESTAMP FEEDBACK

Customer can comment:

``` text
00:12
"Increase text size"

00:27
"Reduce music volume"

00:41
"Change transition"
```

This is a major product differentiator.

------------------------------------------------------------------------

# 25. QUALITY GATE

Before customer receives final video:

``` text
File Exists?
        ↓
Playable?
        ↓
Correct Duration?
        ↓
Correct Resolution?
        ↓
Audio Exists?
        ↓
File Corruption Check?
        ↓
Encoding Valid?
        ↓
PASS
```

Only PASS moves the order to final delivery.

------------------------------------------------------------------------

# 26. PAYMENT ARCHITECTURE

``` text
Create Order
   ↓
Calculate Price
   ↓
Create Payment Order
   ↓
Customer Pays
   ↓
Gateway Webhook
   ↓
Verify Payment
   ↓
Mark PAID
   ↓
Start Matching
```

Never trust only the frontend payment-success callback.

Backend webhook verification is mandatory.

------------------------------------------------------------------------

# 27. PLATFORM COMMISSION

Example:

``` text
Customer pays ₹1,000

Platform commission = 20%
Editor gross payout = ₹800

Payment gateway fees
Taxes
Refund adjustments
Promotional credits
```

must be represented independently.

Do not directly calculate editor wallet as:

``` text
Customer payment - random amount
```

Create proper ledger records.

------------------------------------------------------------------------

# 28. WALLET / LEDGER

Editor financial records:

``` text
EARNING_PENDING
EARNING_AVAILABLE
PAYOUT_REQUESTED
PAYOUT_PROCESSING
PAYOUT_COMPLETED
PAYOUT_FAILED
REFUND_ADJUSTMENT
```

Use immutable financial transactions.

Never simply overwrite the balance.

------------------------------------------------------------------------

# 29. CHAT

Order-based chat:

``` text
Customer
    ↕
Editor
```

Admin can have support access through a separate support mechanism.

Messages can include:

-   text
-   images
-   files
-   voice notes
-   reference links

WebSocket is used for real-time delivery.

------------------------------------------------------------------------

# 30. NOTIFICATION SYSTEM

Channels:

``` text
In-App
Push Notification
Email
```

Events:

``` text
Payment Success
Editor Assigned
Editor Accepted
Editing Started
Draft Ready
Revision Requested
Final Ready
Payment Failed
Refund Completed
```

------------------------------------------------------------------------

# 31. ADMIN COMMAND CENTER

Admin homepage should look like an operations center.

``` text
TODAY

Orders
Revenue
Active Editors
Active Projects
Average ETA
Average Delivery
Revision Rate
Failed Jobs
Refunds
```

Live operational section:

``` text
PROCESSING
WAITING
EDITOR ACTIVE
MEDIA FAILED
SLA RISK
```

------------------------------------------------------------------------

# 32. SEARCH

Admin should search by:

``` text
Order ID
Customer
Editor
Payment ID
Phone
Email
Project
Status
Date
```

------------------------------------------------------------------------

# 33. AUDIT LOG

Admin actions must be recorded.

``` text
admin
action
entity
entity_id
old_value
new_value
timestamp
ip
```

Examples:

``` text
ORDER_REASSIGNED
REFUND_APPROVED
EDITOR_SUSPENDED
PRICE_UPDATED
USER_SUSPENDED
```

------------------------------------------------------------------------

# 34. API STRUCTURE

Do not create one giant controller.

Example:

``` text
/api/v1/user/auth
/api/v1/user/projects
/api/v1/user/orders
/api/v1/user/payments

/api/v1/editor/auth
/api/v1/editor/profile
/api/v1/editor/jobs
/api/v1/editor/orders
/api/v1/editor/earnings

/api/v1/admin/auth
/api/v1/admin/dashboard
/api/v1/admin/users
/api/v1/admin/editors
/api/v1/admin/orders
/api/v1/admin/payments
/api/v1/admin/reports
```

These are application-specific API namespaces.

------------------------------------------------------------------------

# 35. BACKEND MODULE STRUCTURE

``` text
backend/
└── src/main/java/com/editgo/

    ├── common/
    │   ├── exception/
    │   ├── response/
    │   ├── validation/
    │   ├── security/
    │   └── utility/

    ├── user/
    ├── editor/
    ├── admin/

    ├── project/
    ├── order/
    ├── payment/
    ├── pricing/
    ├── matching/
    ├── media/
    ├── revision/
    ├── chat/
    ├── notification/
    ├── payout/
    └── analytics/
```

------------------------------------------------------------------------

# 36. DEVELOPMENT STRATEGY

## PHASE 0 --- PRODUCT FOUNDATION

Before coding:

-   Finalize product requirements
-   Finalize user journeys
-   Finalize editor journeys
-   Finalize admin journeys
-   Finalize order state machine
-   Finalize database ERD
-   Finalize API contracts
-   Finalize monorepo

Deliverables:

``` text
PRD
Architecture
ERD
API Specification
Folder Structure
UI Flow
Order State Machine
```

------------------------------------------------------------------------

# 37. PHASE 1 --- LOCAL DEVELOPMENT

Install:

``` text
Java 21
Flutter
Dart
PostgreSQL
Redis
Docker
Git
GitHub
FFmpeg
Postman
IntelliJ / VS Code
```

Create:

``` text
editgo/
apps/
packages/
backend/
workers/
infrastructure/
docs/
```

------------------------------------------------------------------------

# 38. PHASE 2 --- BACKEND FOUNDATION

Build:

1.  Spring Boot project
2.  PostgreSQL connection
3.  Flyway migrations
4.  Global exception handling
5.  API response format
6.  Logging
7.  Validation
8.  Authentication
9.  Token refresh
10. User API
11. Editor API
12. Admin API

------------------------------------------------------------------------

# 39. PHASE 3 --- USER AUTHENTICATION

Build:

``` text
Register
Login
OTP/password
Refresh token
Logout
Forgot password
Session management
```

User token is accepted only by User APIs.

------------------------------------------------------------------------

# 40. PHASE 4 --- EDITOR ONBOARDING

Build:

``` text
Editor Registration
Profile
Skills
Portfolio
KYC
Availability
Bank/UPI information
Verification
Approval
```

Admin approves editor applications.

------------------------------------------------------------------------

# 41. PHASE 5 --- ADMIN FOUNDATION

Build:

``` text
Admin Login
Dashboard
User Management
Editor Management
Category Management
Pricing Management
Order Management
```

------------------------------------------------------------------------

# 42. PHASE 6 --- PROJECT CREATION

User:

``` text
Create Project
Upload Video
Add Category
Add Instructions
Add Voice Note
Add Reference
Select Speed
```

Backend creates:

``` text
project
project_files
```

------------------------------------------------------------------------

# 43. PHASE 7 --- S3 UPLOAD

Implement:

``` text
Request pre-signed URL
Upload directly to S3
Confirm upload
Create media job
```

Never send large video through Spring Boot.

------------------------------------------------------------------------

# 44. PHASE 8 --- MEDIA WORKER

First version can run locally.

Worker responsibilities:

``` text
Read video
Extract metadata
Generate thumbnail
Generate proxy
Validate file
Update database
```

Later move to Docker worker.

------------------------------------------------------------------------

# 45. PHASE 9 --- PRICING ENGINE

Implement backend service:

``` text
PricingService
```

Input:

``` text
category
duration
complexity
speed
```

Output:

``` text
base_price
complexity_charge
express_charge
tax
discount
final_price
```

------------------------------------------------------------------------

# 46. PHASE 10 --- ETA ENGINE

Implement:

``` text
EtaService
```

Output:

``` text
estimated_minutes
delivery_deadline
```

Later integrate:

``` text
editor workload
historical performance
queue
```

------------------------------------------------------------------------

# 47. PHASE 11 --- PAYMENT

Build:

``` text
Create payment order
Payment page
Webhook
Signature verification
Payment record
Failure handling
Refund
```

Test:

``` text
Success
Failure
Timeout
Duplicate webhook
Webhook retry
Refund
```

------------------------------------------------------------------------

# 48. PHASE 12 --- ORDER ENGINE

Build:

``` text
Create
Pay
Match
Assign
Accept
Start
Draft
Review
Revision
Approve
Quality Check
Final
Complete
```

All transitions must be validated server-side.

------------------------------------------------------------------------

# 49. PHASE 13 --- EDITOR MATCHING

Start simple.

Version 1:

``` text
available editor
+
matching skill
+
lowest queue
```

Version 2:

``` text
skill
+
rating
+
queue
+
performance
+
ETA
```

Version 3:

``` text
historical completion probability
+
quality probability
+
SLA probability
```

Do not build Version 3 on Day 1.

------------------------------------------------------------------------

# 50. PHASE 14 --- EDITOR JOB SYSTEM

Editor:

``` text
Available Jobs
   ↓
View Job
   ↓
Accept
   ↓
Download Proxy
   ↓
Edit
   ↓
Upload Draft
```

------------------------------------------------------------------------

# 51. PHASE 15 --- CUSTOMER REVIEW

Customer:

``` text
Draft Ready
   ↓
Preview
   ↓
Approve
OR
Request Revision
```

Revision requires:

``` text
reason
timestamp
comment
```

------------------------------------------------------------------------

# 52. PHASE 16 --- VERSION MANAGEMENT

Implement:

``` text
V1
V2
V3
Final
```

Never overwrite previous versions.

------------------------------------------------------------------------

# 53. PHASE 17 --- QUALITY ENGINE

Before completion:

``` text
Media validation
Resolution check
Duration check
Audio check
Codec check
Corruption check
```

------------------------------------------------------------------------

# 54. PHASE 18 --- PAYOUT ENGINE

After successful completion:

``` text
Order Completed
   ↓
Calculate Editor Earnings
   ↓
Create Ledger Entry
   ↓
Settlement Available
   ↓
Payout
```

------------------------------------------------------------------------

# 55. PHASE 19 --- REAL-TIME SYSTEM

Introduce WebSocket after basic order system works.

Use for:

``` text
Order status
Chat
Editor notifications
Draft notifications
ETA updates
```

------------------------------------------------------------------------

# 56. PHASE 20 --- REDIS

Use Redis for:

``` text
Sessions
Rate limiting
Temporary data
Caching
Active editor availability
Short-lived locks
```

Do not put permanent business data only in Redis.

------------------------------------------------------------------------

# 57. PHASE 21 --- KAFKA

Only after the core system is stable.

Events:

``` text
video.uploaded
video.analyzed
order.created
order.paid
editor.assigned
draft.submitted
revision.requested
order.completed
payout.created
```

Kafka is for asynchronous/event workloads.

PostgreSQL remains the source of truth.

------------------------------------------------------------------------

# 58. PHASE 22 --- DOCKER

Containerize:

``` text
backend
media-worker
postgres (local only)
redis
kafka
```

Create:

``` text
Dockerfile
docker-compose.yml
```

Local architecture:

``` text
Flutter
   ↓
Spring Boot
   ↓
PostgreSQL
Redis
Kafka
   ↓
Media Worker
   ↓
S3
```

------------------------------------------------------------------------

# 59. PHASE 23 --- TESTING

Testing layers:

## Unit Tests

``` text
PricingService
EtaService
MatchingService
OrderService
PaymentService
```

## Integration Tests

``` text
PostgreSQL
S3
Payment webhook
Order workflow
```

## API Tests

Use Postman/Newman.

## UI Tests

Flutter integration tests.

## Media Tests

Test:

``` text
MP4
MOV
large files
bad files
no audio
high resolution
```

------------------------------------------------------------------------

# 60. LOAD TESTING

Use JMeter.

Test:

``` text
100 concurrent users
500 concurrent users
1000 concurrent requests
```

Important scenarios:

``` text
Login
Create project
Get price
Create order
Order status
WebSocket connections
```

Do NOT load test huge video uploads through the backend if production
uses direct S3 upload.

Test S3 upload separately.

------------------------------------------------------------------------

# 61. SECURITY

Implement:

``` text
HTTPS
JWT
Refresh token rotation
Password hashing
Input validation
Rate limiting
CORS
Secure headers
S3 private buckets
Pre-signed URLs
Webhook signature verification
File type validation
File size limits
Audit logging
Secrets management
```

Never store:

``` text
AWS keys
database passwords
payment secrets
JWT secrets
```

inside Git.

------------------------------------------------------------------------

# 62. FILE SECURITY

Uploaded files must be treated as untrusted.

Validate:

``` text
extension
MIME type
magic bytes
file size
codec
```

Scan suspicious uploads before processing where appropriate.

------------------------------------------------------------------------

# 63. AWS PRODUCTION ARCHITECTURE

Initial production:

``` text
CloudFront
    ↓
Flutter Web

API Gateway / Load Balancer
    ↓
Spring Boot
    ↓
PostgreSQL
Redis

S3
 ↓
Media Worker
 ↓
FFmpeg
```

------------------------------------------------------------------------

# 64. AWS SERVICES

Possible production stack:

``` text
EC2 / ECS / EKS
RDS PostgreSQL
ElastiCache Redis
S3
CloudFront
Route 53
CloudWatch
Secrets Manager
SQS / Kafka depending on scale
```

Do not activate every service immediately.

------------------------------------------------------------------------

# 65. KUBERNETES PHASE

Only after:

-   Docker works
-   CI/CD works
-   monitoring works
-   application is stable
-   traffic justifies it

Kubernetes components:

``` text
Ingress
Deployment
Service
ConfigMap
Secret
HPA
PodDisruptionBudget
```

Later:

``` text
ArgoCD
Helm
Prometheus
Grafana
```

------------------------------------------------------------------------

# 66. CI/CD

GitHub:

``` text
feature/*
    ↓
pull request
    ↓
tests
    ↓
build
    ↓
Docker image
    ↓
staging
    ↓
manual approval
    ↓
production
```

Pipeline stages:

``` text
Lint
Unit Test
Integration Test
Build
Docker Build
Security Scan
Deploy
Health Check
```

------------------------------------------------------------------------

# 67. ENVIRONMENT STRATEGY

Use:

``` text
LOCAL
DEV
STAGING
PRODUCTION
```

Never develop directly against production database.

------------------------------------------------------------------------

# 68. OBSERVABILITY

Production monitoring:

``` text
API latency
Error rate
CPU
Memory
DB connections
Redis
Kafka
Queue size
Media processing duration
S3 failures
Payment failures
```

Alerts:

``` text
API 5xx spike
DB unavailable
Queue stuck
Media job failure spike
Payment webhook failure
Storage failure
SLA risk
```

------------------------------------------------------------------------

# 69. BACKUP STRATEGY

PostgreSQL:

``` text
Automated backups
Point-in-time recovery
Backup retention
Restore testing
```

S3:

``` text
Versioning where necessary
Lifecycle policies
Archive old raw footage
Delete expired temporary files
```

------------------------------------------------------------------------

# 70. COST CONTROL

For a solo developer, cost control is important.

Use:

``` text
S3 lifecycle rules
CloudFront caching
Proxy videos for editors
Delete temporary renders
Database indexes
Redis only where useful
Auto-scaling only when needed
```

Do not keep every original file forever.

------------------------------------------------------------------------

# 71. FILE RETENTION

Suggested policy:

``` text
Raw upload:
30 days / business policy

Draft:
Until order completion + retention period

Final:
Defined customer retention period

Temporary FFmpeg files:
Delete immediately after successful processing
```

The exact retention period should be configurable.

------------------------------------------------------------------------

# 72. DOCUMENTATION

Maintain:

``` text
README.md
ARCHITECTURE.md
DATABASE.md
API.md
DEPLOYMENT.md
SECURITY.md
TESTING.md
RUNBOOK.md
```

Every major module should document:

``` text
Purpose
Input
Output
Database
API
Failure cases
```

------------------------------------------------------------------------

# 73. GIT STRATEGY

``` text
main
develop
feature/*
bugfix/*
hotfix/*
```

Commit examples:

``` text
feat: add user authentication
feat: add s3 upload pipeline
feat: add pricing engine
fix: prevent duplicate payment webhook
```

Never commit:

``` text
.env
AWS credentials
private keys
database passwords
```

------------------------------------------------------------------------

# 74. SOLO DEVELOPER WORK ORDER

Do NOT work on all apps simultaneously.

Recommended sequence:

``` text
1. Architecture
2. Backend foundation
3. Database
4. User authentication
5. User app
6. Project upload
7. Media pipeline
8. Pricing
9. Payment
10. Order engine
11. Editor backend
12. Editor app
13. Revision system
14. Admin portal
15. Notifications
16. Chat
17. Payout
18. Testing
19. Docker
20. CI/CD
21. AWS staging
22. Production
23. Kubernetes
```

------------------------------------------------------------------------

# 75. SOLO DEVELOPER WEEK PLAN

## Week 1

``` text
Requirements
Architecture
Monorepo
GitHub
Flutter projects
Spring Boot project
PostgreSQL
```

## Week 2

``` text
Database
Flyway
Common backend
Authentication
User APIs
```

## Week 3

``` text
User Flutter
Login
Home
Profile
```

## Week 4

``` text
Project creation
Video upload UI
S3 pre-signed upload
```

## Week 5

``` text
FFmpeg
Metadata
Proxy
Thumbnail
```

## Week 6

``` text
Pricing
ETA
Order creation
```

## Week 7

``` text
Payment
Webhook
Payment verification
```

## Week 8

``` text
Order state machine
Order tracking
```

## Week 9

``` text
Editor onboarding
Editor profile
Editor skills
```

## Week 10

``` text
Editor job queue
Editor acceptance
```

## Week 11

``` text
Draft upload
Customer review
```

## Week 12

``` text
Revision
Version management
```

## Week 13

``` text
Admin dashboard
Users
Editors
Orders
```

## Week 14

``` text
Pricing admin
Refunds
Reports
Audit logs
```

## Week 15

``` text
Chat
Notifications
WebSocket
```

## Week 16

``` text
Payout
Ledger
Editor earnings
```

## Week 17

``` text
Unit testing
Integration testing
API testing
```

## Week 18

``` text
JMeter
Load testing
Media testing
Failure testing
```

## Week 19

``` text
Docker
Docker Compose
CI/CD
```

## Week 20

``` text
AWS staging
Monitoring
Backups
Security
```

## Week 21+

``` text
Production
Optimization
Redis
Kafka
Kubernetes
Autoscaling
```

The actual duration can be longer because this is a solo project.

------------------------------------------------------------------------

# 76. MVP --- DO NOT BUILD EVERYTHING

First production MVP should contain only:

``` text
User App
Editor App
Admin Web
Authentication
Project Upload
S3
Video Analysis
Pricing
Payment
Order Matching
Editor Workflow
Draft Delivery
Revision
Final Delivery
Basic Payout
Basic Notifications
```

Do NOT initially build:

``` text
Advanced AI
Complex recommendation engine
Kubernetes
Multi-region
Complex subscriptions
Advanced analytics
Multiple payment gateways
Huge microservice architecture
```

------------------------------------------------------------------------

# 77. V2 FEATURES

After MVP:

``` text
Smart editor matching
Advanced ETA
Subscription
Coupons
Agency accounts
Bulk orders
Timestamp comments
Advanced chat
Editor performance score
Advanced payout
```

------------------------------------------------------------------------

# 78. V3 FEATURES

Scale phase:

``` text
Kafka
Dedicated media workers
Kubernetes
HPA
Advanced observability
Multi-region CDN
Advanced analytics
SLA prediction
Automatic workload balancing
```

------------------------------------------------------------------------

# 79. FUTURE INTELLIGENCE LAYER

The platform can later become much smarter without making AI a
requirement for MVP.

Potential future features:

``` text
Automatic video classification
Editing complexity estimation
Editor skill matching
Delivery time prediction
Quality anomaly detection
Content metadata extraction
Smart pricing recommendation
```

These should be introduced only after enough real platform data exists.

------------------------------------------------------------------------

# 80. FINAL PRODUCTION ARCHITECTURE

``` text
                    ┌───────────────────────┐
                    │       CUSTOMER        │
                    │      Flutter App      │
                    └───────────┬───────────┘
                                │
                                ▼
                    ┌───────────────────────┐
                    │       USER API        │
                    │     Spring Boot       │
                    └───────────┬───────────┘
                                │
                                ▼
                         ┌────────────┐
                         │ PostgreSQL │
                         └────────────┘
                                │
              ┌─────────────────┼─────────────────┐
              ▼                 ▼                 ▼
           Redis             Kafka             S3
              │                 │                 │
              │                 ▼                 ▼
              │          ┌─────────────┐    Media Files
              │          │   Workers   │
              │          └──────┬──────┘
              │                 │
              │               FFmpeg
              │
              ▼
      Real-Time / Cache


                    ┌───────────────────────┐
                    │        EDITOR         │
                    │ Flutter App / Web     │
                    └───────────┬───────────┘
                                │
                                ▼
                    ┌───────────────────────┐
                    │      EDITOR API       │
                    │     Spring Boot       │
                    └───────────────────────┘


                    ┌───────────────────────┐
                    │        ADMIN          │
                    │ Flutter Web Portal    │
                    └───────────┬───────────┘
                                │
                                ▼
                    ┌───────────────────────┐
                    │       ADMIN API       │
                    │     Spring Boot       │
                    └───────────────────────┘
```

------------------------------------------------------------------------

# 81. THE MOST IMPORTANT SOLO-DEVELOPER RULE

The final architecture can be sophisticated.

The implementation should be incremental.

Do this:

``` text
Modular Monolith
      ↓
Stable MVP
      ↓
Docker
      ↓
AWS
      ↓
Redis
      ↓
Kafka
      ↓
Dedicated Workers
      ↓
Kubernetes
```

Do NOT start with:

``` text
Kubernetes
+ Kafka
+ 15 microservices
+ multi-region
+ advanced AI
```

That will make the project difficult for one developer to maintain.

------------------------------------------------------------------------

# 82. DEFINITION OF DONE

A feature is not complete just because the UI works.

For every feature:

``` text
UI
↓
API
↓
Validation
↓
Database
↓
Error Handling
↓
Logging
↓
Security
↓
Testing
↓
Documentation
```

All seven/eight layers should be complete.

------------------------------------------------------------------------

# 83. FINAL DEVELOPMENT CHECKLIST

## Product

-   [ ] User flow
-   [ ] Editor flow
-   [ ] Admin flow
-   [ ] Pricing rules
-   [ ] Order states
-   [ ] Revision rules
-   [ ] Refund rules
-   [ ] Payout rules

## Backend

-   [ ] Authentication
-   [ ] APIs
-   [ ] Database
-   [ ] Validation
-   [ ] Error handling
-   [ ] Logging
-   [ ] WebSocket
-   [ ] Webhooks

## Media

-   [ ] S3
-   [ ] Pre-signed upload
-   [ ] FFmpeg
-   [ ] Metadata
-   [ ] Proxy
-   [ ] Thumbnail
-   [ ] Quality gate
-   [ ] Retention

## Payments

-   [ ] Payment order
-   [ ] Webhook
-   [ ] Verification
-   [ ] Refund
-   [ ] Ledger
-   [ ] Payout

## Editor

-   [ ] Onboarding
-   [ ] KYC
-   [ ] Skills
-   [ ] Job queue
-   [ ] Editing
-   [ ] Draft
-   [ ] Revision
-   [ ] Final delivery

## Admin

-   [ ] Dashboard
-   [ ] Users
-   [ ] Editors
-   [ ] Orders
-   [ ] Payments
-   [ ] Refunds
-   [ ] Pricing
-   [ ] Reports
-   [ ] Audit

## DevOps

-   [ ] GitHub
-   [ ] Docker
-   [ ] CI/CD
-   [ ] AWS
-   [ ] Monitoring
-   [ ] Backup
-   [ ] Security
-   [ ] Production deployment

------------------------------------------------------------------------

# 84. FINAL PRINCIPLE

EditGo should be developed as:

> **Three separate products + one shared monorepo + one modular
> backend + dedicated application APIs + scalable media workers.**

The key architectural rule is:

``` text
SEPARATE PRODUCT EXPERIENCES
          +
SEPARATE API BOUNDARIES
          +
SHARED MONOREPO
          +
MODULAR BACKEND
          +
SCALABLE MEDIA PIPELINE
```

This gives a solo developer a realistic path from:

``` text
Day 1
 ↓
Local Development
 ↓
MVP
 ↓
Staging
 ↓
Production
 ↓
Scale
```

without forcing enterprise-level infrastructure before the product
actually needs it.
