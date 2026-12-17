# 03: Profile, household and gateway
- Profile screen: view and edit name, email, photo (front camera or gallery), password.
- CRUD for household members: name, allergies, diets, calorie target. Use the same values that `DietaryChecker` expects.
- Implement the real `HouseholdGateway` (union of allergies, intersection of diets) and pass it to `RecipesModule.createService(...)`.
Done when: tests cover union, intersection, empty household, and changing an allergy affects recipe suggestions.
