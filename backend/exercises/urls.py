from django.urls import path
from .views import MyExercisesView, CompleteExerciseView

urlpatterns = [
    path('exercises/my-exercises/', MyExercisesView.as_view(), name='my-exercises'),
    path('exercises/<uuid:exercise_id>/complete/', CompleteExerciseView.as_view(), name='complete-exercise'),
]
