# Vérification vocale (Vosk + JNA).
# La version release est optimisée par R8, qui renomme classes et champs. Or la bibliothèque native
# de JNA (libjnidispatch.so) retrouve par leur nom d'origine des classes et des champs Java, par
# exemple le champ « peer » de com.sun.jna.Pointer. En 0.4.0 ce champ était renommé « c », d'où
# « UnsatisfiedLinkError: Can't obtain peer field ID for class com.sun.jna.Pointer » et
# « L'analyse a échoué (modèle non chargé) ». On garde donc ces classes telles quelles.
-keep class com.sun.jna.** { *; }
-keep class org.vosk.** { *; }
-keepclassmembers class * extends com.sun.jna.** { *; }
-dontwarn java.awt.**
-dontwarn com.sun.jna.**
