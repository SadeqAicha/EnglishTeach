from django.contrib import admin
from django.urls import path, include
from django.conf import settings
from django.conf.urls.static import static

urlpatterns = [
    path('admin/', admin.site.urls),
    path('api/auth/', include('accounts.urls')),
    path('api/', include('classes.urls')),
    path('api/', include('quizzes.urls')),
    path('api/', include('content.urls')),
    path('api/', include('exercises.urls')),
    path('api/', include('notifications.urls')),
    path('api/analysis/', include('analysis.urls', namespace='analysis')),
    path('api/', include('challenges.urls')),
] + static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)
