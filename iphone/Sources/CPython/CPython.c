// Python est chargé au lancement plutôt que lié à la compilation : l'app se construit ainsi sans Xcode,
// et une erreur de chargement s'affiche au lieu de fermer l'app.
#include "CPython.h"
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void Objet;
typedef void Reglages;

static Reglages *(*InitConfig_Create)(void);
static void (*InitConfig_Free)(Reglages *);
static int (*InitConfig_GetError)(Reglages *, const char **);
static int (*InitConfig_SetInt)(Reglages *, const char *, int64_t);
static int (*InitConfig_SetStr)(Reglages *, const char *, const char *);
static int (*InitConfig_SetStrList)(Reglages *, const char *, size_t, char *const *);
static int (*InitializeFromInitConfig)(Reglages *);
static void *(*Eval_SaveThread)(void);
static int (*GILState_Ensure)(void);
static void (*GILState_Release)(int);
static Objet *(*Import_ImportModule)(const char *);
static Objet *(*Object_CallMethod)(Objet *, const char *, const char *, ...);
static const char *(*Unicode_AsUTF8)(Objet *);
static void (*DecRef)(Objet *);
static void (*Err_Print)(void);

static int prendre(void *b, const char *nom, void *cible) {
    void *f = dlsym(b, nom);
    memcpy(cible, &f, sizeof f);
    return f != NULL;
}

int hz_demarrer(const char *bibliotheque, const char *maison, const char *executable, const char *const *chemins, int nombre, char *erreur, int taille) {
    void *b = dlopen(bibliotheque, RTLD_NOW | RTLD_GLOBAL);
    if (!b) {
        snprintf(erreur, taille, "%s", dlerror());
        return -1;
    }
    int complet = prendre(b, "PyInitConfig_Create", &InitConfig_Create)
        && prendre(b, "PyInitConfig_Free", &InitConfig_Free)
        && prendre(b, "PyInitConfig_GetError", &InitConfig_GetError)
        && prendre(b, "PyInitConfig_SetInt", &InitConfig_SetInt)
        && prendre(b, "PyInitConfig_SetStr", &InitConfig_SetStr)
        && prendre(b, "PyInitConfig_SetStrList", &InitConfig_SetStrList)
        && prendre(b, "Py_InitializeFromInitConfig", &InitializeFromInitConfig)
        && prendre(b, "PyEval_SaveThread", &Eval_SaveThread)
        && prendre(b, "PyGILState_Ensure", &GILState_Ensure)
        && prendre(b, "PyGILState_Release", &GILState_Release)
        && prendre(b, "PyImport_ImportModule", &Import_ImportModule)
        && prendre(b, "PyObject_CallMethod", &Object_CallMethod)
        && prendre(b, "PyUnicode_AsUTF8", &Unicode_AsUTF8)
        && prendre(b, "Py_DecRef", &DecRef)
        && prendre(b, "PyErr_Print", &Err_Print);
    if (!complet) {
        snprintf(erreur, taille, "Python incomplet");
        return -1;
    }
    Reglages *r = InitConfig_Create();
    if (!r) {
        snprintf(erreur, taille, "mémoire insuffisante");
        return -1;
    }
    if (InitConfig_SetInt(r, "utf8_mode", 1) < 0
        || InitConfig_SetInt(r, "write_bytecode", 0) < 0
        || InitConfig_SetInt(r, "buffered_stdio", 0) < 0
        || InitConfig_SetInt(r, "site_import", 0) < 0
        || InitConfig_SetStr(r, "home", maison) < 0
        || InitConfig_SetStr(r, "executable", executable) < 0
        || InitConfig_SetStrList(r, "module_search_paths", (size_t)nombre, (char *const *)chemins) < 0
        || InitializeFromInitConfig(r) < 0) {
        const char *cause = NULL;
        InitConfig_GetError(r, &cause);
        snprintf(erreur, taille, "%s", cause ? cause : "démarrage impossible");
        InitConfig_Free(r);
        return -1;
    }
    InitConfig_Free(r);
    Eval_SaveThread(); // rend la main : chaque appel la reprend le temps nécessaire
    return 0;
}

char *hz_appeler(const char *fonction, const char *json) {
    int etat = GILState_Ensure();
    char *copie = NULL;
    Objet *module = Import_ImportModule("horizon_moteur");
    Objet *reponse = module ? Object_CallMethod(module, "appeler", "ss", fonction, json) : NULL;
    const char *texte = reponse ? Unicode_AsUTF8(reponse) : NULL;
    if (texte) copie = strdup(texte);
    else Err_Print();
    if (reponse) DecRef(reponse);
    if (module) DecRef(module);
    GILState_Release(etat);
    return copie;
}
