from django.urls import path
from .views import (
    ChallengeListCreateView,
    ChallengeDetailView,
    ChallengeJoinView,
    ChallengeCancelView,
    ChallengeFinishView,
)

urlpatterns = [
    path('challenges/',                            ChallengeListCreateView.as_view(), name='challenge-list-create'),
    path('challenges/<uuid:challenge_id>/',        ChallengeDetailView.as_view(),     name='challenge-detail'),
    path('challenges/<uuid:challenge_id>/join/',   ChallengeJoinView.as_view(),       name='challenge-join'),
    path('challenges/<uuid:challenge_id>/cancel/', ChallengeCancelView.as_view(),     name='challenge-cancel'),
    path('challenges/<uuid:challenge_id>/finish/', ChallengeFinishView.as_view(),     name='challenge-finish'),
]
