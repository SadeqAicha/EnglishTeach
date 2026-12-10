import hashlib
from datetime import timedelta
from django.utils import timezone
from django.contrib.auth import authenticate
from rest_framework import serializers
from rest_framework_simplejwt.tokens import AccessToken
from .models import User, RefreshToken
import secrets


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def generate_refresh_token() -> str:
    return secrets.token_urlsafe(64)


class RegisterSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, min_length=8, max_length=128)
    display_name = serializers.CharField(min_length=1, max_length=100)
    role = serializers.ChoiceField(choices=User.Role.choices)

    class Meta:
        model = User
        fields = ['email', 'password', 'display_name', 'role']

    def validate_email(self, value):
        if User.objects.filter(email=value.lower()).exists():
            raise serializers.ValidationError('This email is already in use.')
        return value.lower()

    def validate_password(self, value):
        if len(value) < 8:
            raise serializers.ValidationError('Password must be at least 8 characters.')
        if len(value) > 128:
            raise serializers.ValidationError('Password must be at most 128 characters.')
        return value

    def create(self, validated_data):
        return User.objects.create_user(
            email=validated_data['email'],
            password=validated_data['password'],
            display_name=validated_data['display_name'],
            role=validated_data['role'],
        )


class LoginSerializer(serializers.Serializer):
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True)

    def validate(self, data):
        user = authenticate(email=data['email'].lower(), password=data['password'])
        if not user or not user.is_active or user.is_deleted:
            raise serializers.ValidationError('Invalid credentials.')
        data['user'] = user
        return data


class TokenRefreshSerializer(serializers.Serializer):
    refresh_token = serializers.CharField()

    def validate_refresh_token(self, value):
        token_hash = hash_token(value)
        try:
            token_obj = RefreshToken.objects.select_related('user').get(
                token_hash=token_hash,
                expires_at__gt=timezone.now(),
            )
        except RefreshToken.DoesNotExist:
            raise serializers.ValidationError('Invalid or expired refresh token.')
        self.context['token_obj'] = token_obj
        return value


def issue_tokens(user: User):
    """Issue a new access + refresh token pair. Returns (access_token_str, refresh_token_str)."""
    # Access token via simplejwt
    access = AccessToken.for_user(user)
    access_str = str(access)

    # Refresh token: generate, hash, store
    raw_refresh = generate_refresh_token()
    token_hash = hash_token(raw_refresh)
    RefreshToken.objects.create(
        user=user,
        token_hash=token_hash,
        expires_at=timezone.now() + timedelta(days=7),
    )
    return access_str, raw_refresh


class UserSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = ['id', 'email', 'display_name', 'role', 'created_at']
