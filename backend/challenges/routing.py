from django.urls import re_path
from .consumers import ChallengeConsumer

websocket_urlpatterns = [
    re_path(r'^ws/challenges/(?P<challenge_id>[0-9a-f-]+)/$', ChallengeConsumer.as_asgi()),
]
