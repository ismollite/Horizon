#ifndef HORIZON_CPYTHON_H
#define HORIZON_CPYTHON_H

/// Démarre le Python embarqué. Renvoie 0, ou -1 avec une explication dans `erreur`.
int hz_demarrer(const char *bibliotheque, const char *maison, const char *executable, const char *const *chemins, int nombre, char *erreur, int taille);

/// Appelle horizon_moteur.appeler(fonction, json) depuis n'importe quel fil. Résultat à libérer avec free(), ou NULL.
char *hz_appeler(const char *fonction, const char *json);

#endif
