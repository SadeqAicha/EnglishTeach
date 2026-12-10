from django.urls import path
from .views import (
    RegisterView,
    LoginView,
    TokenRefreshView,
    AccountDeleteView,
    MeView,
    AvatarView,
    ChangePasswordView,
    ProfileStatsView,
)

urlpatterns = [
    path('register/', RegisterView.as_view(), name='auth-register'),
    path('login/', LoginView.as_view(), name='auth-login'),
    path('token/refresh/', TokenRefreshView.as_view(), name='auth-token-refresh'),
    path('account/', AccountDeleteView.as_view(), name='auth-account-delete'),
    path('me/', MeView.as_view(), name='auth-me'),
    path('avatar/', AvatarView.as_view(), name='auth-avatar'),
    path('change-password/', ChangePasswordView.as_view(), name='auth-change-password'),
    path('stats/', ProfileStatsView.as_view(), name='auth-stats'),
]
