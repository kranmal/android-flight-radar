package uk.ketan.radar;

import android.content.Context;
import android.speech.tts.TextToSpeech;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Reads alerts aloud with the phone's own speech engine. Started the first time it is needed. */
final class Voice {
    private final Context app;
    private final List<String> waiting = new ArrayList<String>();
    private TextToSpeech tts;
    private boolean ready;

    Voice(Context c) { app = c; }

    synchronized void say(String text) {
        if (ready) { speak(text); return; }
        if (waiting.size() < 3) waiting.add(text);
        if (tts != null) return;
        tts = new TextToSpeech(app, new TextToSpeech.OnInitListener() {
            @Override public void onInit(int status) {
                synchronized (Voice.this) {
                    if (status != TextToSpeech.SUCCESS) { waiting.clear(); tts = null; return; }
                    tts.setLanguage(Locale.UK);
                    ready = true;
                    for (String s : waiting) speak(s);
                    waiting.clear();
                }
            }
        });
    }

    private void speak(String text) { tts.speak(text, TextToSpeech.QUEUE_ADD, null, "alert"); }
}
